-- REVIEW ONLY. This is not a migration. Do not execute without explicit approval.
-- Read-only Admin projections. All amounts are integer JOD fils.
begin;

create or replace function private.admin_heritage_trip_projection(target_trip_id uuid)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'id', t.id, 'status', t.status, 'created_at', t.created_at,
    'completed_at', t.completed_at, 'version', t.version,
    'rider_name', (select u.display_name from public.users u where u.id=t.rider_id),
    'driver_name', (select u.display_name from public.users u where u.id=t.driver_id),
    'pickup', t.pickup->>'label', 'destination', t.destination->>'label',
    'fare_fils', t.current_fare_fils, 'currency', t.currency,
    'payment_method', t.payment_method,
    'cash_status', (select p.cash_status from public.payments p
      where p.trip_id=t.id and p.method='cash')
  ) from public.trips t where t.id=target_trip_id;
$$;

create or replace function public.admin_heritage_trip_page(
  requested_filter text default 'all', requested_query text default '',
  requested_limit integer default 20, cursor_created_at timestamptz default null,
  cursor_trip_id uuid default null
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  q text := lower(btrim(coalesce(requested_query, '')));
  day_start timestamptz := date_trunc('day', now() at time zone 'Asia/Amman')
    at time zone 'Asia/Amman';
  day_end timestamptz := (date_trunc('day', now() at time zone 'Asia/Amman')
    + interval '1 day') at time zone 'Asia/Amman';
  result jsonb;
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  perform private.require_nonblocked_admin();
  if requested_filter is null or requested_filter not in ('all','active','completed','cancelled')
    or requested_limit is null or requested_limit not between 1 and 50
    or char_length(q)>100 or ((cursor_created_at is null) <> (cursor_trip_id is null)) then
    raise exception using errcode='22023', message='Invalid trip page request.';
  end if;

  with filtered as materialized (
    select t.* from public.trips t
    left join public.users r on r.id=t.rider_id
    left join public.users d on d.id=t.driver_id
    where (requested_filter='all'
      or (requested_filter='active' and t.status in ('accepted','driverArriving','driverArrived','inProgress'))
      or (requested_filter='completed' and t.status='completed')
      or (requested_filter='cancelled' and t.status in ('cancelledByRider','cancelledByDriver','cancelledByAdmin')))
      and (q='' or strpos(t.id::text,q)>0 or strpos(lower(coalesce(r.display_name,'')),q)>0
        or strpos(lower(coalesce(d.display_name,'')),q)>0)
      and (cursor_created_at is null or (t.created_at,t.id)<(cursor_created_at,cursor_trip_id))
    order by t.created_at desc,t.id desc limit requested_limit+1
  ), page as (
    select * from filtered order by created_at desc,id desc limit requested_limit
  ), today as (
    select status from public.trips where created_at>=day_start and created_at<day_end
  )
  select jsonb_build_object(
    'today_counts',jsonb_build_object(
      'total',(select count(*) from today),
      'active',(select count(*) from today where status in ('accepted','driverArriving','driverArrived','inProgress')),
      'completed',(select count(*) from today where status='completed'),
      'cancelled',(select count(*) from today where status in ('cancelledByRider','cancelledByDriver','cancelledByAdmin'))
    ),
    'items',coalesce((select jsonb_agg(private.admin_heritage_trip_projection(p.id)
      order by p.created_at desc,p.id desc) from page p),'[]'::jsonb),
    'next_cursor',case when (select count(*) from filtered)>requested_limit then
      (select jsonb_build_object('created_at',created_at,'id',id) from page
        order by created_at asc,id asc limit 1) else null end
  ) into result;
  return result;
end;
$$;

create or replace function public.admin_heritage_trip_detail(target_trip_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare t public.trips%rowtype;
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  perform private.require_nonblocked_admin();
  select * into t from public.trips where id=target_trip_id;
  if not found then raise exception using errcode='P0002', message='Trip unavailable.'; end if;
  return private.admin_heritage_trip_projection(t.id);
end;
$$;

create or replace function public.admin_heritage_cash_summary(requested_period text)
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
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  perform private.require_nonblocked_admin();
  if requested_period is null or requested_period not in ('today','week','month') then
    raise exception using errcode='22023', message='Invalid period.';
  end if;
  if requested_period='today' then
    local_start := date_trunc('day',local_now);
    local_end := local_start+interval '1 day';
    step := interval '4 hours';
  elsif requested_period='week' then
    -- Jordan weeks start Saturday.
    local_start := date_trunc('day',local_now)
      - ((extract(dow from local_now)::integer+1)%7)*interval '1 day';
    local_end := local_start+interval '7 days';
    step := interval '1 day';
  else
    local_start := date_trunc('month',local_now);
    local_end := local_start+interval '1 month';
    step := interval '7 days';
  end if;
  start_at := local_start at time zone 'Asia/Amman';
  end_at := local_end at time zone 'Asia/Amman';

  with cash as materialized (
    select t.id,t.completed_at,t.current_fare_fils as fare,
      d.display_name as driver_name,
      case
        when p.method='cash' and p.currency=t.currency and p.final_amount_fils=t.current_fare_fils
          and p.cash_status='paid' and r.id is not null
          and r.payment_id=p.id and r.payment_method='cash'
          and r.currency=t.currency and r.amount_paid_fils=p.final_amount_fils then 'paid'
        when p.method='cash' and p.currency=t.currency and p.final_amount_fils=t.current_fare_fils
          and p.cash_status='cashSelected' then 'cashSelected'
        else 'unverified'
      end as evidence
    from public.trips t
    left join public.payments p on p.trip_id=t.id
    left join public.receipts r on r.trip_id=t.id
    left join public.users d on d.id=t.driver_id
    where t.status='completed' and t.payment_method='cash'
      and t.completed_at>=start_at and t.completed_at<end_at and t.completed_at<=now()
  ), buckets as (
    select x as local_time, x at time zone 'Asia/Amman' as bucket_start,
      least(x+step,local_end) at time zone 'Asia/Amman' as bucket_end
    from generate_series(local_start,local_end-interval '1 second',step) x
  ), recent as (
    select * from cash order by completed_at desc,id desc limit 10
  )
  select jsonb_build_object(
    'period',requested_period,'currency','JOD',
    'total_fils',coalesce((select sum(fare) from cash),0),
    'confirmed_fils',coalesce((select sum(fare) from cash where evidence='paid'),0),
    'unconfirmed_fils',coalesce((select sum(fare) from cash where evidence='cashSelected'),0),
    'unverified_count',(select count(*) from cash where evidence='unverified'),
    'buckets',coalesce((select jsonb_agg(jsonb_build_object(
      'start_at',b.bucket_start,'amount_fils',coalesce((select sum(c.fare) from cash c
        where c.completed_at>=b.bucket_start and c.completed_at<b.bucket_end),0))
      order by b.bucket_start) from buckets b),'[]'::jsonb),
    'recent',coalesce((select jsonb_agg(jsonb_build_object(
      'trip_id',id,'completed_at',completed_at,'amount_fils',fare,
      'status',evidence,'driver_name',driver_name) order by completed_at desc,id desc)
      from recent),'[]'::jsonb)
  ) into result;
  return result;
end;
$$;

revoke all on function private.admin_heritage_trip_projection(uuid)
  from public,anon,authenticated,service_role;
revoke all on function public.admin_heritage_trip_page(text,text,integer,timestamptz,uuid),
  public.admin_heritage_trip_detail(uuid),public.admin_heritage_cash_summary(text)
  from public,anon,authenticated,service_role;
grant execute on function public.admin_heritage_trip_page(text,text,integer,timestamptz,uuid),
  public.admin_heritage_trip_detail(uuid),public.admin_heritage_cash_summary(text)
  to authenticated;
commit;
