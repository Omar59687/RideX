begin;

-- Use the trusted GoTrue session check for Admin surface RPCs. Application
-- status remains the existing text enum: pending, approved, rejected.

create or replace function public.admin_list_driver_applications(
  requested_status text default 'pending',
  requested_limit integer default 20,
  cursor_created_at timestamptz default null,
  cursor_driver_id uuid default null
)
returns table (
  driver_user_id uuid, display_name text, email text, approval_status text,
  rejection_reason text, created_at timestamptz, updated_at timestamptz,
  version integer
)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  perform private.require_nonblocked_admin();
  if requested_status is null or requested_status not in ('pending','approved','rejected')
    or requested_limit is null or requested_limit not between 1 and 50
    or ((cursor_created_at is null) <> (cursor_driver_id is null)) then
    raise exception using errcode='22023', message='Driver application page request is invalid.';
  end if;
  return query
  select p.user_id,u.display_name,u.email,p.approval_status,p.rejection_reason,
    p.created_at,p.updated_at,p.version
  from public.driver_profiles p join public.users u on u.id=p.user_id
  where u.role='driver' and p.approval_status=requested_status
    and (cursor_created_at is null or (p.created_at,p.user_id)<(cursor_created_at,cursor_driver_id))
  order by p.created_at desc,p.user_id desc limit requested_limit;
end;
$$;

create or replace function public.admin_get_driver_application(target_driver_user_id uuid)
returns table (
  driver_user_id uuid, display_name text, email text, approval_status text,
  rejection_reason text, created_at timestamptz, updated_at timestamptz,
  version integer
)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  perform private.require_nonblocked_admin();
  return query
  select p.user_id,u.display_name,u.email,p.approval_status,p.rejection_reason,
    p.created_at,p.updated_at,p.version
  from public.driver_profiles p join public.users u on u.id=p.user_id
  where p.user_id=target_driver_user_id and u.role='driver';
  if not found then
    raise exception using errcode='P0002', message='Driver application was not found.';
  end if;
end;
$$;

-- One version-checked command serializes decisions on the canonical Driver
-- account/profile. It preserves the legacy ability to re-review approved or
-- rejected applications while preventing stale concurrent overwrites.
create or replace function public.admin_decide_driver_application(
  target_driver_user_id uuid,
  expected_profile_version integer,
  requested_decision text,
  requested_rejection_reason text default null
)
returns public.driver_profiles
language plpgsql security definer set search_path = '' as $$
declare
  caller_id uuid;
  target_user public.users%rowtype;
  target_profile public.driver_profiles%rowtype;
  normalized_reason text := btrim(coalesce(requested_rejection_reason,''));
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  caller_id := private.require_nonblocked_admin();
  if expected_profile_version is null or expected_profile_version < 1 then
    raise exception using errcode='22023', message='A positive Driver profile version is required.';
  end if;
  if requested_decision is null or requested_decision not in ('approve','reject') then
    raise exception using errcode='22023', message='Driver decision must be approve or reject.';
  end if;
  if requested_decision='reject' and char_length(normalized_reason) not between 1 and 500 then
    raise exception using errcode='22023', message='A rejection reason is required.';
  end if;
  if requested_decision='approve' and requested_rejection_reason is not null then
    raise exception using errcode='22023', message='Approval cannot include a rejection reason.';
  end if;

  select * into target_user from public.users where id=target_driver_user_id for update;
  if not found or target_user.role <> 'driver' then
    raise exception using errcode='P0002', message='Target Driver account was not found.';
  end if;
  select * into target_profile from public.driver_profiles
    where user_id=target_driver_user_id for update;
  if not found then
    raise exception using errcode='P0002', message='Driver application was not found.';
  end if;
  if target_profile.version <> expected_profile_version then
    raise exception using errcode='40001', message='Driver application version is stale.';
  end if;
  if requested_decision='reject' then
    perform 1 from public.trips where driver_id=target_driver_user_id
      and status not in ('completed','cancelledByRider','cancelledByDriver','cancelledByAdmin','failed')
      for update;
    if found then
      raise exception using errcode='55000', message='A Driver assigned to a nonterminal Trip must be terminated before rejection.';
    end if;
  end if;

  perform set_config('ridex.audit_actor_id',caller_id::text,true);
  if requested_decision='approve' then
    perform set_config('ridex.audit_action','admin.driver_approved',true);
    update public.driver_profiles set approval_status='approved',rejection_reason=null
      where user_id=target_driver_user_id returning * into target_profile;
    perform private.reconcile_driver_availability(target_driver_user_id);
  else
    perform private.reconcile_driver_availability(target_driver_user_id);
    perform set_config('ridex.audit_action','admin.driver_rejected',true);
    perform set_config('ridex.audit_reason',normalized_reason,true);
    update public.driver_profiles set approval_status='rejected',rejection_reason=normalized_reason
      where user_id=target_driver_user_id returning * into target_profile;
    update public.driver_availability set state='offline',vehicle_id=null,
      reserved_booking_request_id=null,active_trip_id=null,last_heartbeat_at=null
      where driver_id=target_driver_user_id;
  end if;
  return target_profile;
end;
$$;

-- Preserve the established signatures for existing callers. Each wrapper
-- snapshots the version and delegates to the single serialized command.
create or replace function public.admin_approve_driver(target_user_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare profile_version integer;
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  perform private.require_nonblocked_admin();
  select p.version into profile_version from public.driver_profiles p
  join public.users u on u.id=p.user_id and u.role='driver'
  where p.user_id=target_user_id;
  if not found then raise exception using errcode='P0002', message='Target Driver account was not found.'; end if;
  perform public.admin_decide_driver_application(target_user_id,profile_version,'approve',null);
end;
$$;

create or replace function public.admin_reject_driver(target_user_id uuid, reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare profile_version integer;
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  perform private.require_nonblocked_admin();
  select p.version into profile_version from public.driver_profiles p
  join public.users u on u.id=p.user_id and u.role='driver'
  where p.user_id=target_user_id;
  if not found then raise exception using errcode='P0002', message='Target Driver account was not found.'; end if;
  perform public.admin_decide_driver_application(target_user_id,profile_version,'reject',reason);
end;
$$;

-- Admin Trip reads expose only canonical identity, status, timestamps and
-- version. No route, payment or profile fields are projected.

create or replace function public.admin_list_trips(
  requested_limit integer default 20,
  cursor_created_at timestamptz default null,
  cursor_trip_id uuid default null
)
returns table (
  trip_id uuid, rider_id uuid, driver_id uuid, status public.trip_status,
  created_at timestamptz, updated_at timestamptz, completed_at timestamptz,
  terminated_at timestamptz, version integer
)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  perform private.require_nonblocked_admin();
  if requested_limit is null or requested_limit not between 1 and 100
    or ((cursor_created_at is null) <> (cursor_trip_id is null)) then
    raise exception using errcode='22023', message='Trip page request is invalid.';
  end if;
  return query select t.id,t.rider_id,t.driver_id,t.status,t.created_at,t.updated_at,
    t.completed_at,t.terminated_at,t.version from public.trips t
    where cursor_created_at is null or (t.created_at,t.id)<(cursor_created_at,cursor_trip_id)
    order by t.created_at desc,t.id desc limit requested_limit;
end;
$$;

create or replace function public.admin_get_trip(target_trip_id uuid)
returns table (
  trip_id uuid, rider_id uuid, driver_id uuid, status public.trip_status,
  created_at timestamptz, updated_at timestamptz, completed_at timestamptz,
  terminated_at timestamptz, version integer
)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  perform private.require_nonblocked_admin();
  return query select t.id,t.rider_id,t.driver_id,t.status,t.created_at,t.updated_at,
    t.completed_at,t.terminated_at,t.version from public.trips t where t.id=target_trip_id;
  if not found then raise exception using errcode='P0002', message='Trip was not found.'; end if;
end;
$$;

-- Cash-only, read-only projection. Card rows and all provider/card fields are
-- excluded at the database boundary; amounts/statuses remain canonical.
create or replace function public.admin_recent_cash_payments()
returns table (
  payment_id uuid, trip_id uuid, booking_request_id uuid,
  final_amount_fils integer, currency text, cash_status public.cash_payment_status,
  version integer
)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  perform private.require_nonblocked_admin();
  return query select p.id,p.trip_id,p.booking_request_id,p.final_amount_fils,
    p.currency,p.cash_status,p.version from public.payments p
    where p.method='cash' order by p.created_at desc,p.id asc limit 50;
end;
$$;

revoke all on function public.admin_list_driver_applications(text,integer,timestamptz,uuid),
  public.admin_get_driver_application(uuid),
  public.admin_decide_driver_application(uuid,integer,text,text),
  public.admin_approve_driver(uuid), public.admin_reject_driver(uuid,text),
  public.admin_list_trips(integer,timestamptz,uuid),
  public.admin_get_trip(uuid), public.admin_recent_cash_payments()
  from public,anon,authenticated,service_role;
grant execute on function public.admin_list_driver_applications(text,integer,timestamptz,uuid),
  public.admin_get_driver_application(uuid),
  public.admin_decide_driver_application(uuid,integer,text,text),
  public.admin_approve_driver(uuid), public.admin_reject_driver(uuid,text),
  public.admin_list_trips(integer,timestamptz,uuid),
  public.admin_get_trip(uuid), public.admin_recent_cash_payments() to authenticated;

commit;
