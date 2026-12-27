-- REVIEW ONLY. Not a migration. Do not execute without separate approval.
-- Read-only Admin projections. Existing help assignment and resolution RPCs
-- remain the only support mutation paths. No raw audit payloads are exposed.
begin;

create or replace function public.admin_heritage_support_counts()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  day_start timestamptz := date_trunc('day', now() at time zone 'Asia/Amman')
    at time zone 'Asia/Amman';
  day_end timestamptz := (date_trunc('day', now() at time zone 'Asia/Amman')
    + interval '1 day') at time zone 'Asia/Amman';
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active session required.';
  end if;
  perform private.require_nonblocked_admin();
  return (select jsonb_build_object(
    'open', count(*) filter (where status='open'),
    'assigned', count(*) filter (where status='assigned'),
    'resolved_today', count(*) filter (where status='resolved'
      and resolved_at >= day_start and resolved_at < day_end and resolved_at <= now()),
    'priority', count(*) filter (where status <> 'resolved' and priority in ('high','urgent'))
  ) from public.help_requests);
end;
$$;

-- The period is the current Jordan civil week (Saturday first), month or year.
-- Outcomes are current statuses of trips CREATED in the period through now.
-- Completion rate is completed / (completed + cancelled + failed).
create or replace function public.admin_heritage_report(requested_period text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  local_now timestamp := now() at time zone 'Asia/Amman';
  local_start timestamp;
  local_end timestamp;
  step interval;
  start_at timestamptz;
  end_at timestamptz;
  result jsonb;
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active session required.';
  end if;
  perform private.require_nonblocked_admin();
  if requested_period = 'week' then
    local_start := date_trunc('day',local_now)
      - ((extract(dow from local_now)::int + 1) % 7) * interval '1 day';
    local_end := local_start + interval '7 days';
    step := interval '1 day';
  elsif requested_period = 'month' then
    local_start := date_trunc('month',local_now);
    local_end := local_start + interval '1 month';
    step := interval '1 day';
  elsif requested_period = 'year' then
    local_start := date_trunc('year',local_now);
    local_end := local_start + interval '1 year';
    step := interval '1 month';
  else
    raise exception using errcode='22023', message='Invalid report period.';
  end if;
  start_at := local_start at time zone 'Asia/Amman';
  end_at := local_end at time zone 'Asia/Amman';
  with trips as materialized (
    select created_at, status from public.trips
    where created_at >= start_at and created_at < end_at and created_at <= now()
  ), buckets as (
    select x at time zone 'Asia/Amman' as begins,
      least(x+step,local_end) at time zone 'Asia/Amman' as ends
    from generate_series(local_start, local_end - interval '1 second', step) x
  )
  select jsonb_build_object(
    'period', requested_period, 'start_at', start_at, 'observed_at', now(),
    'new_riders', (select count(*) from public.users where role='rider'
      and created_at >= start_at and created_at < end_at and created_at <= now()),
    'new_drivers', (select count(*) from public.users where role='driver'
      and created_at >= start_at and created_at < end_at and created_at <= now()),
    'completed', (select count(*) from trips where status='completed'),
    'cancelled', (select count(*) from trips where status in
      ('cancelledByRider','cancelledByDriver','cancelledByAdmin')),
    'failed', (select count(*) from trips where status='failed'),
    'buckets', (select jsonb_agg(jsonb_build_object('start_at', b.begins,
      'created', (select count(*) from trips t where t.created_at >= b.begins
        and t.created_at < b.ends)) order by b.begins) from buckets b)
  ) into result;
  return result;
end;
$$;

-- Only administrative action identifiers and timestamps are projected.
-- Reasons, raw data, tokens and request context are deliberately excluded.
create or replace function public.admin_heritage_audit_page(
  cursor_at timestamptz default null, cursor_id uuid default null
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active session required.';
  end if;
  perform private.require_nonblocked_admin();
  if (cursor_at is null) <> (cursor_id is null) then
    raise exception using errcode='22023', message='Invalid audit cursor.';
  end if;
  with candidates as materialized (
    select id, occurred_at, action, actor_user_id, target_user_id
    from public.audit_records
    where (action like 'admin.%' or action in ('help_request.assigned','help_request.resolved'))
      and (cursor_at is null or (occurred_at,id) < (cursor_at,cursor_id))
    order by occurred_at desc, id desc limit 21
  ), page as (
    select * from candidates order by occurred_at desc, id desc limit 20
  )
  select jsonb_build_object(
    'items', coalesce((select jsonb_agg(jsonb_build_object('id',id,
      'occurred_at',occurred_at,'action',action,'actor_id',actor_user_id,
      'target_id',target_user_id) order by occurred_at desc,id desc) from page), '[]'::jsonb),
    'next', case when (select count(*) from candidates)>20 then
      (select jsonb_build_object('id',id,'occurred_at',occurred_at) from page
        order by occurred_at asc,id asc limit 1) else null end
  ) into result;
  return result;
end;
$$;

revoke all on function public.admin_heritage_support_counts(),
  public.admin_heritage_report(text),
  public.admin_heritage_audit_page(timestamptz,uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.admin_heritage_support_counts(),
  public.admin_heritage_report(text),
  public.admin_heritage_audit_page(timestamptz,uuid) to authenticated;
commit;
