begin;

-- Canonical intermediate-stop progression. Stop order remains immutable; this
-- migration adds only authoritative reach evidence and an authenticated RPC.
alter table public.trip_stops
  add column if not exists reached_at timestamptz,
  add column if not exists reached_by uuid references public.users (id) on delete restrict;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'trip_stops_reach_pair'
      and conrelid = 'public.trip_stops'::regclass
  ) then
    alter table public.trip_stops
      add constraint trip_stops_reach_pair check
        ((reached_at is null) = (reached_by is null));
  end if;
end $$;

create or replace function public.driver_reach_trip_stop(
  target_trip_id uuid,
  target_sequence integer,
  expected_version integer,
  idempotency_key text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  locked_user public.users%rowtype;
  locked_profile public.driver_profiles%rowtype;
  current_trip public.trips%rowtype;
  target_stop public.trip_stops%rowtype;
  prior_result jsonb;
  fingerprint text;
  result jsonb;
begin
  if caller_id is null or target_trip_id is null
      or target_sequence is null or target_sequence not between 1 and 3
      or expected_version is null or expected_version < 1
      or idempotency_key is null
      or char_length(btrim(idempotency_key)) not between 1 and 128 then
    raise exception using errcode = '22023',
      message = 'A valid stop command is required.';
  end if;

  select * into locked_user from public.users where id = caller_id for share;
  select * into locked_profile from public.driver_profiles
  where user_id = caller_id for share;
  if locked_user.id is null or locked_user.role <> 'driver'
      or locked_user.is_blocked or locked_profile.user_id is null
      or locked_profile.approval_status <> 'approved' then
    raise exception using errcode = '42501',
      message = 'Only an approved, non-blocked Driver can confirm Trip stops.';
  end if;

  select * into current_trip
  from public.trips
  where id = target_trip_id and driver_id = caller_id
  for update;
  if not found then
    raise exception using errcode = '42501',
      message = 'Trip is not available to this Driver.';
  end if;

  fingerprint := encode(extensions.digest(
    convert_to(target_trip_id::text || ':' || target_sequence::text, 'UTF8'),
    'sha256'), 'hex');
  select canonical_result into prior_result
  from public.command_idempotency_keys as command_key
  where command_key.actor_user_id = caller_id and command_key.command_scope = 'trip'
    and command_key.idempotency_key = btrim(driver_reach_trip_stop.idempotency_key);
  if found then
    if (select command_key.payload_fingerprint from public.command_idempotency_keys as command_key
        where command_key.actor_user_id = caller_id and command_key.command_scope = 'trip'
          and command_key.idempotency_key = btrim(driver_reach_trip_stop.idempotency_key))
        <> fingerprint then
      raise exception using errcode = '23505',
        message = 'Idempotency key was used for a different command.';
    end if;
    return prior_result;
  end if;

  if current_trip.version <> expected_version then
    raise exception using errcode = '40001', message = 'Trip version is stale.';
  end if;
  if current_trip.status <> 'inProgress' then
    raise exception using errcode = '55000',
      message = 'Stops can only be confirmed during an active Trip.';
  end if;
  select * into target_stop from public.trip_stops
  where trip_id = target_trip_id and sequence = target_sequence
  for update;
  if not found then
    raise exception using errcode = '22023', message = 'Stop does not exist.';
  end if;
  if target_stop.reached_at is not null then
    raise exception using errcode = '55000', message = 'Stop was already reached.';
  end if;
  if exists (select 1 from public.trip_stops
             where trip_id = target_trip_id and sequence < target_sequence
               and reached_at is null) then
    raise exception using errcode = '55000',
      message = 'Stops must be confirmed in order.';
  end if;

  perform set_config('ridex.trip_stop_mutation', 'on', true);
  update public.trip_stops set reached_at = statement_timestamp(), reached_by = caller_id
  where id = target_stop.id returning * into target_stop;
  update public.trips set updated_at = statement_timestamp()
  where id = target_trip_id returning * into current_trip;
  result := jsonb_build_object(
    'trip_id', current_trip.id, 'sequence', target_sequence,
    'reached_at', target_stop.reached_at, 'version', current_trip.version);
  insert into public.command_idempotency_keys (
    actor_user_id, command_scope, idempotency_key, payload_fingerprint,
    canonical_result
  ) values (
    caller_id, 'trip', btrim(driver_reach_trip_stop.idempotency_key),
    fingerprint, result
  );
  return result;
end;
$$;

create or replace function private.prevent_premature_trip_completion()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'completed' and old.status <> 'completed'
      and exists (select 1 from public.trip_stops
                  where trip_id = old.id and reached_at is null) then
    raise exception using errcode = '55000',
      message = 'All intermediate stops must be reached before completion.';
  end if;
  return new;
end;
$$;

drop trigger if exists trips_require_completed_stops on public.trips;
create trigger trips_require_completed_stops
before update of status on public.trips
for each row execute function private.prevent_premature_trip_completion();

revoke all on function public.driver_reach_trip_stop(uuid, integer, integer, text)
  from public, anon, service_role;
grant execute on function public.driver_reach_trip_stop(uuid, integer, integer, text)
  to authenticated;
revoke all on function private.prevent_premature_trip_completion()
  from public, anon, authenticated, service_role;

commit;
