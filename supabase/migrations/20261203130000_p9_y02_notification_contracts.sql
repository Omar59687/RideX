begin;

-- Require a live GoTrue session for every authenticated notification read.
-- The dynamic lookup keeps migration replay independent of GoTrue's private
-- schema while failing closed when the session table is absent.
create or replace function private.notification_session_is_active()
returns boolean
language plpgsql volatile security definer set search_path = '' as $$
declare
  actor_id uuid := auth.uid();
  session_claim text := auth.jwt() ->> 'session_id';
  session_id uuid;
  token_exp text := auth.jwt() ->> 'exp';
  session_actor uuid;
begin
  if actor_id is null or session_claim is null
    or session_claim !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    or token_exp is null or token_exp !~ '^[0-9]{1,12}$'
    or token_exp::bigint <= extract(epoch from clock_timestamp()) then
    return false;
  end if;
  session_id := session_claim::uuid;
  if not exists (
    select 1 from public.users u
    where u.id = actor_id and u.role in ('rider', 'driver', 'admin') and not u.is_blocked
  ) then return false; end if;
  begin
    execute 'select s.user_id from auth.sessions s where s.id=$1 and s.user_id=$2 and (to_jsonb(s)->>''not_after'' is null or (to_jsonb(s)->>''not_after'')::timestamptz > clock_timestamp())'
      into session_actor using session_id, actor_id;
  exception when undefined_table or undefined_column then
    return false;
  end;
  return coalesce(session_actor = actor_id, false);
end;
$$;

revoke all on function private.notification_session_is_active() from public, anon, authenticated, service_role;
grant execute on function private.notification_session_is_active() to authenticated;

drop policy notifications_recipient_or_admin_select on public.notifications;
create policy notifications_recipient_or_admin_select on public.notifications
for select to authenticated using (
  private.notification_session_is_active()
  and (expires_at is null or expires_at > clock_timestamp())
  and exists (
    select 1 from public.users u
    where u.id = auth.uid() and not u.is_blocked
      and (u.id = notifications.recipient_user_id or u.role = 'admin')
  )
);

create or replace function public.user_list_notifications(
  requested_limit integer default 20,
  cursor_created_at timestamptz default null,
  cursor_id uuid default null
)
returns setof public.notifications
language plpgsql volatile security definer set search_path = '' as $$
declare actor_id uuid := auth.uid();
begin
  if not private.notification_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  if requested_limit is null or requested_limit < 1 or requested_limit > 100
    or ((cursor_created_at is null) <> (cursor_id is null)) then
    raise exception using errcode='22023', message='Notification page request is invalid.';
  end if;
  return query
    select n.* from public.notifications n
    where n.recipient_user_id = actor_id
      and (n.expires_at is null or n.expires_at > clock_timestamp())
      and (cursor_created_at is null or (n.created_at, n.id) < (cursor_created_at, cursor_id))
    order by n.created_at desc, n.id desc
    limit requested_limit;
end;
$$;

create or replace function public.user_get_notification(target_notification_id uuid)
returns public.notifications
language plpgsql volatile security definer set search_path = '' as $$
declare actor_id uuid := auth.uid(); result public.notifications%rowtype;
begin
  if not private.notification_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  select n.* into result from public.notifications n
  where n.id = target_notification_id and n.recipient_user_id = actor_id
    and (n.expires_at is null or n.expires_at > clock_timestamp());
  if not found then
    raise exception using errcode='42501', message='Notification is unavailable to this user.';
  end if;
  return result;
end;
$$;

create or replace function public.user_unread_notification_count()
returns bigint
language plpgsql volatile security definer set search_path = '' as $$
declare actor_id uuid := auth.uid(); result bigint;
begin
  if not private.notification_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  select count(*) into result from public.notifications n
  where n.recipient_user_id = actor_id and n.read_at is null
    and (n.expires_at is null or n.expires_at > clock_timestamp());
  return result;
end;
$$;

create or replace function public.user_mark_notification_read(target_notification_id uuid)
returns public.notifications language plpgsql security definer set search_path = '' as $$
declare actor_id uuid := auth.uid(); result public.notifications%rowtype;
begin
  if not private.notification_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  select n.* into result from public.notifications n
  where n.id = target_notification_id and n.recipient_user_id = actor_id
    and (n.expires_at is null or n.expires_at > clock_timestamp()) for update;
  if not found then
    raise exception using errcode='42501', message='Notification is unavailable to this user.';
  end if;
  if result.read_at is null then
    update public.notifications set read_at = clock_timestamp()
    where id = result.id returning * into result;
    perform private.write_audit_record(actor_id, 'notification.read', actor_id, null,
      jsonb_build_object('notification_id', result.id), jsonb_build_object('read_at', result.read_at));
  end if;
  return result;
end;
$$;

create or replace function public.user_mark_all_notifications_read()
returns bigint language plpgsql security definer set search_path = '' as $$
declare actor_id uuid := auth.uid(); affected bigint;
begin
  if not private.notification_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  update public.notifications n set read_at = clock_timestamp()
  where n.recipient_user_id = actor_id and n.read_at is null
    and (n.expires_at is null or n.expires_at > clock_timestamp());
  get diagnostics affected = row_count;
  return affected;
end;
$$;

revoke all on function public.user_list_notifications(integer,timestamptz,uuid),
  public.user_get_notification(uuid), public.user_unread_notification_count(),
  public.user_mark_notification_read(uuid), public.user_mark_all_notifications_read()
  from public, anon, authenticated, service_role;
grant execute on function public.user_list_notifications(integer,timestamptz,uuid),
  public.user_get_notification(uuid), public.user_unread_notification_count(),
  public.user_mark_notification_read(uuid), public.user_mark_all_notifications_read()
  to authenticated;

commit;
