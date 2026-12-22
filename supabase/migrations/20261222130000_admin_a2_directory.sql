-- PROPOSAL ONLY. Review and test in an explicitly approved isolated database.
-- This file is deliberately outside supabase/migrations. No deployment is implied.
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
      p.approval_status,a.state::text as availability,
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
      or (not b.is_blocked and b.approval_status='approved' and b.availability=requested_filter))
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
      'available',(select count(*) from base where not is_blocked and approval_status='approved' and availability='available'),
      'reserved',(select count(*) from base where not is_blocked and approval_status='approved' and availability='reserved'),
      'onTrip',(select count(*) from base where not is_blocked and approval_status='approved' and availability='onTrip'),
      'offline',(select count(*) from base where not is_blocked and approval_status='approved' and availability='offline')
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

-- Versioned wrapper around the existing audited blocking command. The original
-- command enforces nonterminal-trip restrictions while holding its locks.
create or replace function public.admin_heritage_set_account_blocked(
  target_user_id uuid, expected_version integer, requested_blocked boolean, reason text
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  caller uuid;
  target public.users%rowtype;
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  caller := private.require_nonblocked_admin();
  if target_user_id is null or target_user_id=caller or expected_version is null
    or expected_version<1 or requested_blocked is null
    or char_length(btrim(coalesce(reason,''))) not between 1 and 500 then
    raise exception using errcode='22023', message='Account update is invalid.';
  end if;
  select * into target from public.users where id=target_user_id for update;
  if not found or target.role not in ('rider','driver') then
    raise exception using errcode='P0002', message='Account unavailable.';
  end if;
  if target.version<>expected_version or target.is_blocked=requested_blocked then
    raise exception using errcode='40001', message='Account changed. Refresh before retrying.';
  end if;
  perform public.admin_set_user_blocked(target_user_id,requested_blocked,btrim(reason));
  select * into target from public.users where id=target_user_id;
  return jsonb_build_object('id',target.id,'blocked',target.is_blocked,'version',target.version);
end;
$$;

revoke all on function public.admin_heritage_account_directory(text,text,text,integer,timestamptz,uuid),
  public.admin_heritage_set_account_blocked(uuid,integer,boolean,text)
  from public,anon,authenticated,service_role;
grant execute on function public.admin_heritage_account_directory(text,text,text,integer,timestamptz,uuid),
  public.admin_heritage_set_account_blocked(uuid,integer,boolean,text) to authenticated;
commit;
