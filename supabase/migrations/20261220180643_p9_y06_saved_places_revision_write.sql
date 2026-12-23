begin;

create table private.rider_saved_place_write_receipts (
  rider_id uuid not null references public.rider_profiles(user_id) on delete cascade,
  operation_id uuid not null,
  request jsonb not null,
  result jsonb not null,
  primary key (rider_id, operation_id)
);
alter table private.rider_saved_place_write_receipts enable row level security;
revoke all on private.rider_saved_place_write_receipts
  from public, anon, authenticated, service_role;

create function public.rider_write_saved_place(
  expected_rider_id uuid,
  operation_id uuid,
  place_id uuid,
  expected_revision bigint,
  requested_label text,
  requested_kind public.saved_place_kind,
  requested_location jsonb,
  requested_provider_name text default null,
  requested_provider_place_reference text default null
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  payload jsonb := jsonb_build_array(place_id, expected_revision, requested_label,
    requested_kind, requested_location, requested_provider_name,
    requested_provider_place_reference);
  receipt private.rider_saved_place_write_receipts%rowtype;
  saved public.rider_saved_places%rowtype;
  outcome jsonb;
begin
  if actor is null or actor is distinct from expected_rider_id
      or not private.rider_saved_place_session_is_active() then
    raise exception using errcode = '42501', message = 'Unauthorized rider session.';
  end if;
  if operation_id is null or place_id is null or expected_revision is null
      or expected_revision < 0 or requested_kind is null then
    raise exception using errcode = '22023', message = 'Invalid saved place operation.';
  end if;

  -- Match the lock order of existing writes. The row predicate below also
  -- serializes with the conditional delete, which only takes a row lock.
  perform pg_advisory_xact_lock(hashtextextended('rider_saved_places:' || actor::text, 0));
  select * into receipt from private.rider_saved_place_write_receipts r
    where r.rider_id = actor and r.operation_id = rider_write_saved_place.operation_id;
  if found then
    if receipt.request is distinct from payload then
      raise exception using errcode = '22023', message = 'Saved place operation was reused.';
    end if;
    return receipt.result;
  end if;

  begin
    if expected_revision = 0 then
      insert into public.rider_saved_places (
        id, rider_id, label, kind, location, provider_name, provider_place_reference
      ) values (
        place_id, actor, btrim(requested_label), requested_kind, requested_location,
        requested_provider_name, requested_provider_place_reference
      ) on conflict do nothing returning * into saved;
    else
      update public.rider_saved_places s
        set label = btrim(requested_label), kind = requested_kind,
          location = requested_location, provider_name = requested_provider_name,
          provider_place_reference = requested_provider_place_reference
        where s.id = place_id and s.rider_id = actor and s.revision = expected_revision
        returning * into saved;
    end if;
  exception when unique_violation then
    -- Another saved place already occupies the requested Home or Work slot.
    saved := null;
  end;
  outcome := case when saved.id is null then jsonb_build_object('status', 'conflict')
    else jsonb_build_object('status', 'applied', 'place', to_jsonb(saved)) end;
  insert into private.rider_saved_place_write_receipts
    values (actor, operation_id, payload, outcome);
  return outcome;
end;
$$;

revoke all on function public.rider_write_saved_place(
  uuid, uuid, uuid, bigint, text, public.saved_place_kind, jsonb, text, text
) from public, anon, authenticated, service_role;
grant execute on function public.rider_write_saved_place(
  uuid, uuid, uuid, bigint, text, public.saved_place_kind, jsonb, text, text
) to authenticated;

commit;
