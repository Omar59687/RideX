-- Forward migration: coalesce missing driver_availability rows to 'offline'
-- for approved drivers in public.admin_heritage_account_directory (defined in
-- 20261222130000_admin_a2_directory.sql).
begin;

create or replace function public.admin_heritage_account_directory(
  requested_role text, requested_filter text default 'all',
  requested_query text default '', requested_limit integer default 20,
  cursor_created_at timestamptz default null, cursor_user_id uuid default null
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  result jsonb;
  q text := lower(btrim(coalesce(requested_query, '')));
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  perform private.require_nonblocked_admin();
  if requested_role is null or requested_role not in ('rider','driver')
    or requested_filter is null
    or (requested_role='rider' and requested_filter not in ('all','active','suspended'))
    or (requested_role='driver' and requested_filter not in ('all','available','reserved','onTrip','offline','pending','rejected','suspended'))
    or requested_limit is null or requested_limit not between 1 and 50
    or char_length(q)>100
    or ((cursor_created_at is null) <> (cursor_user_id is null)) then
    raise exception using errcode='22023', message='Directory request is invalid.';
  end if;

  with base as materialized (
    select u.id,u.display_name,u.email,u.role,u.is_blocked,u.created_at,u.version,
      p.approval_status,
      case
        when u.role='driver' and p.approval_status='approved'
          then coalesce(a.state::text,'offline')
        else a.state::text
      end as availability,
      v.make,v.model,v.model_year,v.color,v.registration_plate
    from public.users u
    left join public.driver_profiles p on p.user_id=u.id and u.role='driver'
    left join public.driver_availability a on a.driver_id=u.id and u.role='driver'
    left join public.vehicles v on v.driver_id=u.id and v.is_active and u.role='driver'
    where u.role=requested_role
  ), filtered as (
    select * from base b
    where (requested_filter='all'
      or (requested_filter='active' and not b.is_blocked)
      or (requested_filter='suspended' and b.is_blocked)
      or (not b.is_blocked and requested_filter in ('pending','rejected') and b.approval_status=requested_filter)
      or (not b.is_blocked and b.approval_status='approved' and coalesce(b.availability,'offline')=requested_filter))
      and (q='' or strpos(lower(b.display_name),q)>0 or strpos(lower(b.email),q)>0
        or strpos(b.id::text,q)>0 or strpos(lower(coalesce(b.make,'') || ' ' ||
          coalesce(b.model,'') || ' ' || coalesce(b.registration_plate,'')),q)>0)
      and (cursor_created_at is null or (b.created_at,b.id)<(cursor_created_at,cursor_user_id))
    order by b.created_at desc,b.id desc limit requested_limit+1
  ), page as (
    select * from filtered order by created_at desc,id desc limit requested_limit
  )
  select jsonb_build_object(
    'counts', jsonb_build_object(
      'total',(select count(*) from base),
      'suspended',(select count(*) from base where is_blocked),
      'pending',(select count(*) from public.driver_profiles p join public.users u on u.id=p.user_id
                 where u.role='driver' and not u.is_blocked and p.approval_status='pending'),
      'available',(select count(*) from base where not is_blocked and approval_status='approved' and coalesce(availability,'offline')='available'),
      'reserved',(select count(*) from base where not is_blocked and approval_status='approved' and coalesce(availability,'offline')='reserved'),
      'onTrip',(select count(*) from base where not is_blocked and approval_status='approved' and coalesce(availability,'offline')='onTrip'),
      'offline',(select count(*) from base where not is_blocked and approval_status='approved' and coalesce(availability,'offline')='offline')
    ),
    'items',coalesce((select jsonb_agg(jsonb_build_object(
      'id',p.id,'name',p.display_name,'email',p.email,'role',p.role,
      'blocked',p.is_blocked,'created_at',p.created_at,'version',p.version,
      'approval',p.approval_status,'availability',p.availability,
      'vehicle',case when p.make is null then null else jsonb_build_object(
        'make',p.make,'model',p.model,'year',p.model_year,'color',p.color,'plate',p.registration_plate) end,
      'completed_rides',(select count(*) from public.trips t where t.status='completed'
         and ((p.role='rider' and t.rider_id=p.id) or (p.role='driver' and t.driver_id=p.id)))
    ) order by p.created_at desc,p.id desc) from page p),'[]'::jsonb),
    'next_cursor',case when (select count(*) from filtered)>requested_limit then
      (select jsonb_build_object('created_at',created_at,'id',id) from page order by created_at asc,id asc limit 1)
      else null end
  ) into result;
  return result;
end;
$$;

revoke all on function public.admin_heritage_account_directory(text,text,text,integer,timestamptz,uuid)
  from public,anon,authenticated,service_role;
grant execute on function public.admin_heritage_account_directory(text,text,text,integer,timestamptz,uuid)
  to authenticated;
commit;
