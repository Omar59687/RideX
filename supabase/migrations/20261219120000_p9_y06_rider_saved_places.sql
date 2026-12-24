begin;

-- Rider Saved Places (Batch 6 — P9 Y06)
-- Backward-compatible server-side persistence with session-bound ownership RLS,
-- Home/Work uniqueness, concurrency-safe 12-place limit, coordinate validation,
-- and authoritative RPC contracts.
-- NOTE: Prepared locally; NOT deployed to hosted Supabase without authorization.

do $$
begin
  if not exists (
    select 1
    from pg_type t
    join pg_namespace n on n.oid = t.typnamespace
    where n.nspname = 'public' and t.typname = 'saved_place_kind'
  ) then
    create type public.saved_place_kind as enum (
      'home',
      'work',
      'shopping_bag',
      'grad_cap',
      'bookmark'
    );
  end if;
end $$;

create or replace function private.is_valid_saved_place_location(location_value jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(
    private.is_valid_route_location(location_value)
    and (
      not location_value ? 'address'
      or (
        jsonb_typeof(location_value -> 'address') = 'string'
        and char_length(btrim(location_value ->> 'address')) between 1 and 240
      )
    ),
    false
  );
$$;

revoke all on function private.is_valid_saved_place_location(jsonb)
  from public, anon, authenticated, service_role;

create or replace function private.rider_saved_place_session_is_active()
returns boolean
language sql
volatile
security definer
set search_path = ''
as $$
  select
    private.notification_session_is_active()
    and exists (
      select 1
      from public.users u
      where u.id = auth.uid()
        and u.role = 'rider'
        and u.is_blocked is false
    );
$$;

revoke all on function private.rider_saved_place_session_is_active()
  from public, anon, authenticated, service_role;
grant execute on function private.rider_saved_place_session_is_active()
  to authenticated;

create table if not exists public.rider_saved_places (
  id uuid primary key default gen_random_uuid(),
  rider_id uuid not null references public.rider_profiles (user_id) on delete cascade,
  label text not null,
  kind public.saved_place_kind not null default 'bookmark',
  location jsonb not null,
  provider_name text,
  provider_place_reference text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint rider_saved_places_label_bounded check (
    char_length(btrim(label)) between 1 and 80
  ),
  constraint rider_saved_places_location_valid check (
    private.is_valid_saved_place_location(location)
  ),
  constraint rider_saved_places_provider_name_bounded check (
    provider_name is null
    or char_length(btrim(provider_name)) between 1 and 40
  ),
  constraint rider_saved_places_provider_ref_bounded check (
    provider_place_reference is null
    or char_length(btrim(provider_place_reference)) between 1 and 255
  )
);

-- At most one pinned Home and one pinned Work per rider
create unique index if not exists rider_saved_places_one_home_idx
  on public.rider_saved_places (rider_id)
  where kind = 'home';

create unique index if not exists rider_saved_places_one_work_idx
  on public.rider_saved_places (rider_id)
  where kind = 'work';

create index if not exists rider_saved_places_rider_updated_idx
  on public.rider_saved_places (rider_id, updated_at desc);

drop trigger if exists rider_saved_places_set_updated_at on public.rider_saved_places;
create trigger rider_saved_places_set_updated_at
  before update on public.rider_saved_places
  for each row execute function public.set_updated_at();

-- Concurrency-safe 12-place cap per rider using a transaction-scoped advisory lock
create or replace function private.enforce_saved_places_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  existing_count integer;
begin
  perform pg_advisory_xact_lock(
    hashtextextended('rider_saved_places:' || new.rider_id::text, 0)
  );

  select count(*) into existing_count
  from public.rider_saved_places
  where rider_id = new.rider_id;

  if existing_count >= 12 then
    raise exception using
      errcode = '54000',
      message = 'Saved places limit (12) reached.';
  end if;

  return new;
end;
$$;

revoke all on function private.enforce_saved_places_limit()
  from public, anon, authenticated, service_role;

drop trigger if exists rider_saved_places_limit_trigger on public.rider_saved_places;
create trigger rider_saved_places_limit_trigger
  before insert on public.rider_saved_places
  for each row execute function private.enforce_saved_places_limit();

alter table public.rider_saved_places enable row level security;

drop policy if exists rider_saved_places_owner_select on public.rider_saved_places;
create policy rider_saved_places_owner_select
  on public.rider_saved_places for select to authenticated
  using (
    rider_id = auth.uid()
    and private.rider_saved_place_session_is_active()
  );

drop policy if exists rider_saved_places_owner_insert on public.rider_saved_places;
create policy rider_saved_places_owner_insert
  on public.rider_saved_places for insert to authenticated
  with check (
    rider_id = auth.uid()
    and private.rider_saved_place_session_is_active()
  );

drop policy if exists rider_saved_places_owner_update on public.rider_saved_places;
create policy rider_saved_places_owner_update
  on public.rider_saved_places for update to authenticated
  using (
    rider_id = auth.uid()
    and private.rider_saved_place_session_is_active()
  )
  with check (
    rider_id = auth.uid()
    and private.rider_saved_place_session_is_active()
  );

drop policy if exists rider_saved_places_owner_delete on public.rider_saved_places;
create policy rider_saved_places_owner_delete
  on public.rider_saved_places for delete to authenticated
  using (
    rider_id = auth.uid()
    and private.rider_saved_place_session_is_active()
  );

-- Authoritative RPCs matching P9 contract conventions
create or replace function public.rider_list_saved_places()
returns setof public.rider_saved_places
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_id uuid := auth.uid();
begin
  if not private.rider_saved_place_session_is_active() then
    raise exception using errcode = '42501', message = 'Active authenticated Rider session required.';
  end if;

  return query
    select sp.*
    from public.rider_saved_places sp
    where sp.rider_id = actor_id
    order by
      case sp.kind
        when 'home' then 0
        when 'work' then 1
        else 2
      end,
      sp.updated_at desc;
end;
$$;

create or replace function public.rider_upsert_saved_place(
  target_place_id uuid default null,
  requested_label text default null,
  requested_kind public.saved_place_kind default 'bookmark',
  requested_location jsonb default null,
  requested_provider_name text default null,
  requested_provider_place_reference text default null
)
returns public.rider_saved_places
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_id uuid := auth.uid();
  cleaned_label text := nullif(btrim(requested_label), '');
  cleaned_provider_name text := nullif(btrim(requested_provider_name), '');
  cleaned_provider_ref text := nullif(btrim(requested_provider_place_reference), '');
  result public.rider_saved_places%rowtype;
begin
  if not private.rider_saved_place_session_is_active() then
    raise exception using errcode = '42501', message = 'Active authenticated Rider session required.';
  end if;

  if cleaned_label is null or char_length(cleaned_label) > 80 then
    raise exception using errcode = '22023', message = 'Saved place label must be 1..80 characters.';
  end if;

  if requested_location is null or not private.is_valid_saved_place_location(requested_location) then
    raise exception using errcode = '22023', message = 'Saved place location or coordinates are invalid.';
  end if;

  if cleaned_provider_name is not null and char_length(cleaned_provider_name) > 40 then
    raise exception using errcode = '22023', message = 'Provider name is invalid.';
  end if;

  if cleaned_provider_ref is not null and char_length(cleaned_provider_ref) > 255 then
    raise exception using errcode = '22023', message = 'Provider place reference is invalid.';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('rider_saved_places:' || actor_id::text, 0)
  );

  -- Update by explicit owned ID if provided
  if target_place_id is not null then
    update public.rider_saved_places
    set
      label = cleaned_label,
      kind = requested_kind,
      location = requested_location,
      provider_name = cleaned_provider_name,
      provider_place_reference = cleaned_provider_ref
    where id = target_place_id
      and rider_id = actor_id
    returning * into result;

    if found then
      return result;
    end if;
  end if;

  -- Upsert singleton Home/Work slot safely without violating partial unique index
  if requested_kind in ('home', 'work') then
    update public.rider_saved_places
    set
      label = cleaned_label,
      location = requested_location,
      provider_name = cleaned_provider_name,
      provider_place_reference = cleaned_provider_ref
    where rider_id = actor_id
      and kind = requested_kind
    returning * into result;

    if found then
      return result;
    end if;
  end if;

  insert into public.rider_saved_places (
    rider_id,
    label,
    kind,
    location,
    provider_name,
    provider_place_reference
  )
  values (
    actor_id,
    cleaned_label,
    requested_kind,
    requested_location,
    cleaned_provider_name,
    cleaned_provider_ref
  )
  returning * into result;

  return result;
end;
$$;

create or replace function public.rider_delete_saved_place(target_place_id uuid)
returns boolean
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_id uuid := auth.uid();
  deleted_count integer;
begin
  if not private.rider_saved_place_session_is_active() then
    raise exception using errcode = '42501', message = 'Active authenticated Rider session required.';
  end if;

  delete from public.rider_saved_places
  where id = target_place_id
    and rider_id = actor_id;

  get diagnostics deleted_count = row_count;
  return deleted_count > 0;
end;
$$;

revoke all on function
  public.rider_list_saved_places(),
  public.rider_upsert_saved_place(uuid, text, public.saved_place_kind, jsonb, text, text),
  public.rider_delete_saved_place(uuid)
  from public, anon, authenticated, service_role;

grant execute on function
  public.rider_list_saved_places(),
  public.rider_upsert_saved_place(uuid, text, public.saved_place_kind, jsonb, text, text),
  public.rider_delete_saved_place(uuid)
  to authenticated;

commit;
