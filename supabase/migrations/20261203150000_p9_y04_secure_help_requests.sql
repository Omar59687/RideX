begin;

-- Keep the existing table, unique requester/key index, version trigger,
-- administrative workflow, and audit stream. The active-session helper was
-- introduced by P9-Y03 and checks JWT expiry plus the live GoTrue session.
drop policy if exists help_requests_requester_or_admin_select on public.help_requests;
create policy help_requests_requester_or_admin_select on public.help_requests
  for select to authenticated using (
    private.rating_session_is_active()
    and exists (
      select 1 from public.users u
      where u.id = auth.uid() and not u.is_blocked
        and (u.id = help_requests.requester_user_id or u.role = 'admin')
    )
  );

-- Authenticated clients read through RLS/RPC only; writes remain behind the
-- guarded submission/admin functions. The service role retains existing DML.
revoke insert, update, delete, truncate, references, trigger
  on table public.help_requests from public, anon, authenticated;
grant select on table public.help_requests to authenticated;

create or replace function public.user_create_help_request(
  requested_category_code text,
  requested_subject text,
  requested_message text,
  requested_priority public.help_request_priority default 'normal',
  target_trip_id uuid default null,
  target_payment_id uuid default null,
  requested_idempotency_key text default null
)
returns public.help_requests
language plpgsql security definer set search_path = '' as $$
declare
  caller_id uuid := auth.uid();
  result public.help_requests%rowtype;
  normalized_category text := btrim(coalesce(requested_category_code, ''));
  normalized_subject text := btrim(coalesce(requested_subject, ''));
  normalized_message text := btrim(coalesce(requested_message, ''));
  normalized_key text := nullif(btrim(coalesce(requested_idempotency_key, '')), '');
begin
  if not private.rating_session_is_active() or not exists (
    select 1 from public.users u where u.id = caller_id
      and u.role in ('rider', 'driver') and not u.is_blocked
  ) then
    raise exception using errcode = '42501',
      message = 'Active non-blocked Rider or Driver session required.';
  end if;

  if normalized_category not in ('trip', 'payment', 'safety', 'account', 'other')
    or char_length(normalized_subject) not between 1 and 160
    or char_length(normalized_message) not between 1 and 4000
    or requested_priority is null
    or (requested_idempotency_key is not null and normalized_key is null)
    or (normalized_key is not null and char_length(normalized_key) not between 1 and 128) then
    raise exception using errcode = '22023', message = 'HelpRequest fields are invalid.';
  end if;
  if private.contains_payment_card_data(normalized_subject)
    or private.contains_payment_card_data(normalized_message) then
    raise exception using errcode = '22023',
      message = 'HelpRequest content must not include payment card data.';
  end if;

  if target_trip_id is not null and not exists (
    select 1 from public.trips t where t.id = target_trip_id
      and (t.rider_id = caller_id or t.driver_id = caller_id)
  ) then
    raise exception using errcode = '42501',
      message = 'Help request Trip must belong to the requester.';
  end if;
  if target_payment_id is not null and not exists (
    select 1 from public.payments p where p.id = target_payment_id and p.rider_id = caller_id
  ) then
    raise exception using errcode = '42501',
      message = 'Help request Payment must belong to the requester.';
  end if;
  if target_trip_id is not null and target_payment_id is not null and not exists (
    select 1 from public.payments p where p.id = target_payment_id and p.trip_id = target_trip_id
  ) then
    raise exception using errcode = '22023',
      message = 'Help request Payment must match its Trip.';
  end if;

  insert into public.help_requests (
    requester_user_id, category_code, subject, message, priority,
    trip_id, payment_id, idempotency_key
  ) values (
    caller_id, normalized_category, normalized_subject, normalized_message,
    requested_priority, target_trip_id, target_payment_id, normalized_key
  ) on conflict (requester_user_id, idempotency_key)
    where idempotency_key is not null do nothing
    returning * into result;

  if not found then
    select h.* into result from public.help_requests h
    where h.requester_user_id = caller_id and h.idempotency_key = normalized_key
    for share;
    if not found or result.category_code <> normalized_category
      or result.subject <> normalized_subject or result.message <> normalized_message
      or result.priority <> requested_priority
      or result.trip_id is distinct from target_trip_id
      or result.payment_id is distinct from target_payment_id then
      raise sqlstate 'PT409' using message = 'help_request_idempotency_conflict';
    end if;
    -- An identical retry returns the original persisted row and adds no audit.
    return result;
  end if;

  perform private.write_audit_record(caller_id, 'help_request.created', caller_id, null,
    '{}'::jsonb, jsonb_build_object('help_request_id', result.id,
      'category_code', result.category_code));
  return result;
end;
$$;

create or replace function public.user_list_help_requests(
  requested_limit integer default 20,
  cursor_created_at timestamptz default null,
  cursor_id uuid default null
)
returns table (
  id uuid, requester_user_id uuid, category_code text, subject text, message text,
  priority public.help_request_priority, trip_id uuid, payment_id uuid,
  status public.help_request_status, created_at timestamptz, updated_at timestamptz,
  resolved_at timestamptz, version integer
)
language plpgsql volatile security definer set search_path = '' as $$
declare
  caller_id uuid := auth.uid();
  caller_role text;
begin
  if not private.rating_session_is_active() then
    raise exception using errcode = '42501', message = 'Active authenticated session required.';
  end if;
  if requested_limit is null or requested_limit not between 1 and 100
    or ((cursor_created_at is null) <> (cursor_id is null)) then
    raise exception using errcode = '22023', message = 'HelpRequest page request is invalid.';
  end if;
  select u.role into caller_role from public.users u
  where u.id = caller_id and not u.is_blocked;
  if caller_role not in ('rider', 'driver', 'admin') or caller_role is null then
    raise exception using errcode = '42501', message = 'HelpRequest history is unavailable to this user.';
  end if;

  return query
  select h.id, h.requester_user_id, h.category_code, h.subject, h.message,
    h.priority, h.trip_id, h.payment_id, h.status, h.created_at, h.updated_at,
    h.resolved_at, h.version
  from public.help_requests h
  where (caller_role = 'admin' or h.requester_user_id = caller_id)
    and (cursor_created_at is null or (h.created_at, h.id) < (cursor_created_at, cursor_id))
  order by h.created_at desc, h.id desc
  limit requested_limit;
end;
$$;

create or replace function public.user_get_help_request(target_help_request_id uuid)
returns table (
  id uuid, requester_user_id uuid, category_code text, subject text, message text,
  priority public.help_request_priority, trip_id uuid, payment_id uuid,
  status public.help_request_status, created_at timestamptz, updated_at timestamptz,
  resolved_at timestamptz, version integer
)
language plpgsql volatile security definer set search_path = '' as $$
declare
  caller_id uuid := auth.uid();
  caller_role text;
begin
  if not private.rating_session_is_active() then
    raise exception using errcode = '42501', message = 'Active authenticated session required.';
  end if;
  select u.role into caller_role from public.users u
  where u.id = caller_id and not u.is_blocked;
  if caller_role not in ('rider', 'driver', 'admin') or caller_role is null then
    raise exception using errcode = '42501', message = 'HelpRequest is unavailable to this user.';
  end if;
  return query
  select h.id, h.requester_user_id, h.category_code, h.subject, h.message,
    h.priority, h.trip_id, h.payment_id, h.status, h.created_at, h.updated_at,
    h.resolved_at, h.version
  from public.help_requests h
  where h.id = target_help_request_id
    and (caller_role = 'admin' or h.requester_user_id = caller_id);
  if not found then
    raise exception using errcode = '42501', message = 'HelpRequest is unavailable to this user.';
  end if;
end;
$$;

-- Keep existing Admin workflow and optimistic versions, adding the live-session
-- guard. Resolve continues to enforce the Cash/Card-data filter from migration 019.
create or replace function public.admin_assign_help_request(
  target_help_request_id uuid, expected_version integer, target_admin_id uuid
)
returns public.help_requests
language plpgsql security definer set search_path = '' as $$
declare caller_id uuid; result public.help_requests%rowtype;
begin
  if not private.rating_session_is_active() then
    raise exception using errcode = '42501', message = 'Active authenticated session required.';
  end if;
  caller_id := private.require_nonblocked_admin();
  if expected_version is null or expected_version < 1 then
    raise exception using errcode = '22023', message = 'A positive expected version is required.';
  end if;
  if not exists (select 1 from public.users where id = target_admin_id and role = 'admin' and not is_blocked) then
    raise exception using errcode = '22023', message = 'Help request assignee must be a non-blocked Admin.';
  end if;
  select * into result from public.help_requests where id = target_help_request_id for update;
  if not found or result.status <> 'open' then
    raise exception using errcode = '55000', message = 'Only open HelpRequests can be assigned.';
  end if;
  if result.version <> expected_version then
    raise exception using errcode = '40001', message = 'Help request version is stale.';
  end if;
  update public.help_requests set status = 'assigned', assigned_admin_id = target_admin_id
  where id = result.id returning * into result;
  perform private.write_audit_record(caller_id, 'help_request.assigned', result.requester_user_id, null,
    jsonb_build_object('help_request_id', result.id, 'version', expected_version),
    jsonb_build_object('assigned_admin_id', target_admin_id, 'version', result.version));
  return result;
end;
$$;

create or replace function public.admin_resolve_help_request(
  target_help_request_id uuid, expected_version integer, requested_resolution_summary text
)
returns public.help_requests
language plpgsql security definer set search_path = '' as $$
declare
  caller_id uuid;
  result public.help_requests%rowtype;
  normalized_summary text := btrim(coalesce(requested_resolution_summary, ''));
begin
  if not private.rating_session_is_active() then
    raise exception using errcode = '42501', message = 'Active authenticated session required.';
  end if;
  caller_id := private.require_nonblocked_admin();
  if expected_version is null or expected_version < 1 then
    raise exception using errcode = '22023', message = 'A positive expected version is required.';
  end if;
  if char_length(normalized_summary) not between 1 and 1000 then
    raise exception using errcode = '22023', message = 'A bounded resolution summary is required.';
  end if;
  if private.contains_payment_card_data(normalized_summary) then
    raise exception using errcode = '22023', message = 'HelpRequest resolution must not include payment card data.';
  end if;
  select * into result from public.help_requests where id = target_help_request_id for update;
  if not found or result.status <> 'assigned' then
    raise exception using errcode = '55000', message = 'Only assigned HelpRequests can be resolved.';
  end if;
  if result.version <> expected_version then
    raise exception using errcode = '40001', message = 'Help request version is stale.';
  end if;
  update public.help_requests set status = 'resolved', resolution_summary = normalized_summary,
    resolved_at = now() where id = result.id returning * into result;
  perform private.write_audit_record(caller_id, 'help_request.resolved', result.requester_user_id, null,
    jsonb_build_object('help_request_id', result.id, 'version', expected_version),
    jsonb_build_object('version', result.version));
  return result;
end;
$$;

revoke all on function public.user_create_help_request(text,text,text,public.help_request_priority,uuid,uuid,text),
  public.user_list_help_requests(integer,timestamptz,uuid), public.user_get_help_request(uuid),
  public.admin_assign_help_request(uuid,integer,uuid),
  public.admin_resolve_help_request(uuid,integer,text) from public, anon, authenticated, service_role;
grant execute on function public.user_create_help_request(text,text,text,public.help_request_priority,uuid,uuid,text),
  public.user_list_help_requests(integer,timestamptz,uuid), public.user_get_help_request(uuid),
  public.admin_assign_help_request(uuid,integer,uuid),
  public.admin_resolve_help_request(uuid,integer,text) to authenticated;

commit;
