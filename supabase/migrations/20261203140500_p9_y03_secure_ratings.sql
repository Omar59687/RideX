begin;

-- Rating operations accept only an unexpired JWT backed by a live GoTrue
-- session. Missing Auth session metadata fails closed on minimal installations.
create or replace function private.rating_session_is_active()
returns boolean language plpgsql volatile security definer set search_path = '' as $$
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

revoke all on function private.rating_session_is_active() from public, anon, authenticated, service_role;
grant execute on function private.rating_session_is_active() to authenticated;

drop policy ratings_safe_select on public.ratings;
create policy ratings_safe_select on public.ratings for select to authenticated using (
  private.rating_session_is_active()
  and exists (
    select 1 from public.users u
    where u.id = auth.uid() and not u.is_blocked
      and (u.id = ratings.rater_user_id or u.id = ratings.ratee_user_id or u.role = 'admin')
  )
);

create or replace function public.rider_create_rating(
  target_trip_id uuid,
  requested_score smallint,
  requested_comment text default null,
  requested_feedback_tags jsonb default '[]'::jsonb
)
returns public.ratings
language plpgsql security definer set search_path = '' as $$
declare
  caller_id uuid := auth.uid();
  target_trip public.trips%rowtype;
  result public.ratings%rowtype;
  violated_constraint text;
  normalized_tags jsonb := coalesce(requested_feedback_tags, '[]'::jsonb);
  normalized_comment text := nullif(btrim(requested_comment), '');
begin
  if not private.rating_session_is_active() or not exists (
    select 1 from public.users u where u.id = caller_id and u.role = 'rider' and not u.is_blocked
  ) then
    raise exception using errcode='42501', message='Active non-blocked Rider session required.';
  end if;

  -- Serialize competing submissions on the canonical Trip before reading the
  -- existing Rating. The unique Trip constraint remains the final race guard.
  select t.* into target_trip from public.trips t where t.id = target_trip_id for update;
  if not found or target_trip.status <> 'completed' or target_trip.rider_id <> caller_id then
    raise exception using errcode='42501', message='Only the completed Trip Rider can create this Rating.';
  end if;
  if requested_score is null or requested_score not between 1 and 5 then
    raise exception using errcode='22023', message='Rating score is invalid.';
  end if;
  if jsonb_typeof(normalized_tags) <> 'array' then
    raise exception using errcode='22023', message='Rating feedback tags are invalid.';
  end if;
  if not private.is_valid_feedback_tags(normalized_tags) then
    raise exception using errcode='22023', message='Rating feedback tags are invalid.';
  end if;
  if requested_comment is not null
    and char_length(btrim(requested_comment)) not between 1 and 1000 then
    raise exception using errcode='22023', message='Rating comment is invalid.';
  end if;

  if exists (select 1 from public.ratings r where r.trip_id = target_trip.id) then
    raise sqlstate 'PT409' using message='rating_duplicate';
  end if;

  begin
    insert into public.ratings (trip_id, rater_user_id, ratee_user_id, score, comment, feedback_tags)
    values (target_trip.id, caller_id, target_trip.driver_id, requested_score,
      normalized_comment, normalized_tags)
    returning * into result;
  exception when unique_violation then
    get stacked diagnostics violated_constraint = constraint_name;
    if violated_constraint = 'ratings_trip_id_key' then
      raise sqlstate 'PT409' using message='rating_duplicate';
    end if;
    raise;
  end;

  perform private.write_audit_record(caller_id, 'rating.created', target_trip.driver_id, null,
    jsonb_build_object('trip_id', target_trip.id),
    jsonb_build_object('rating_id', result.id, 'score', result.score));
  return result;
end;
$$;

create or replace function public.user_list_ratings(
  requested_scope text default 'submitted',
  requested_limit integer default 20,
  cursor_created_at timestamptz default null,
  cursor_id uuid default null
)
returns setof public.ratings
language plpgsql volatile security definer set search_path = '' as $$
declare
  actor_id uuid := auth.uid();
  actor_role text;
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  if requested_limit is null or requested_limit < 1 or requested_limit > 100
    or ((cursor_created_at is null) <> (cursor_id is null)) then
    raise exception using errcode='22023', message='Rating page request is invalid.';
  end if;
  select u.role into actor_role from public.users u where u.id = actor_id and not u.is_blocked;
  if requested_scope = 'submitted' and actor_role = 'rider' then
    return query select r.* from public.ratings r where r.rater_user_id = actor_id
      and (cursor_created_at is null or (r.created_at, r.id) < (cursor_created_at, cursor_id))
      order by r.created_at desc, r.id desc limit requested_limit;
  elsif requested_scope = 'received' and actor_role = 'driver' then
    return query select r.* from public.ratings r where r.ratee_user_id = actor_id
      and (cursor_created_at is null or (r.created_at, r.id) < (cursor_created_at, cursor_id))
      order by r.created_at desc, r.id desc limit requested_limit;
  else
    raise exception using errcode='42501', message='Rating history is unavailable to this user.';
  end if;
end;
$$;

create or replace function public.user_get_rating(target_rating_id uuid)
returns public.ratings
language plpgsql volatile security definer set search_path = '' as $$
declare
  actor_id uuid := auth.uid();
  actor_role text;
  result public.ratings%rowtype;
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  select u.role into actor_role from public.users u where u.id = actor_id and not u.is_blocked;
  select r.* into result from public.ratings r
  where r.id = target_rating_id
    and (r.rater_user_id = actor_id or r.ratee_user_id = actor_id or actor_role = 'admin');
  if not found then
    raise exception using errcode='42501', message='Rating is unavailable to this user.';
  end if;
  return result;
end;
$$;

revoke all on table public.ratings from public, anon, authenticated;
grant select on table public.ratings to authenticated;
revoke all on function private.rating_session_is_active() from public, anon, service_role;
grant execute on function private.rating_session_is_active() to authenticated;
revoke all on function public.rider_create_rating(uuid,smallint,text,jsonb),
  public.user_list_ratings(text,integer,timestamptz,uuid),
  public.user_get_rating(uuid) from public, anon, authenticated, service_role;
grant execute on function public.rider_create_rating(uuid,smallint,text,jsonb),
  public.user_list_ratings(text,integer,timestamptz,uuid),
  public.user_get_rating(uuid) to authenticated;

commit;
