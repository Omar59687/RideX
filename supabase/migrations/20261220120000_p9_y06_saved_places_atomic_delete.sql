begin;

-- Rider Saved Places — Atomic Conditional Delete & Server-Controlled Revision (P9 Y06-V3)
-- Adds a monotonic server-controlled revision column on public.rider_saved_places
-- and an atomic conditional delete RPC so stale offline deletions can never
-- destroy newer concurrent server edits, even when an update races between
-- conflict inspection and deletion.
-- NOTE: Prepared locally; NOT deployed to hosted Supabase without authorization.

alter table public.rider_saved_places
  add column if not exists revision bigint not null default 1;

alter table public.rider_saved_places
  drop constraint if exists rider_saved_places_revision_positive;

alter table public.rider_saved_places
  add constraint rider_saved_places_revision_positive
  check (revision >= 1);

create or replace function private.increment_saved_place_revision()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.revision := greatest(coalesce(old.revision, 0), 0) + 1;
  return new;
end;
$$;

revoke all on function private.increment_saved_place_revision()
  from public, anon, authenticated, service_role;

drop trigger if exists rider_saved_places_bump_revision on public.rider_saved_places;
create trigger rider_saved_places_bump_revision
  before update on public.rider_saved_places
  for each row execute function private.increment_saved_place_revision();

-- Atomic conditional delete RPC:
-- Returns:
--   'deleted'   — row existed, belonged to auth.uid(), matched revision/updated_at, and was deleted atomically.
--   'not_found' — row does not exist for auth.uid() (idempotent / already deleted / unauthorized).
--   'conflict'  — row belongs to auth.uid() but has a strictly newer revision or updated_at; NOT deleted.
create or replace function public.rider_delete_saved_place_if_unmodified(
  target_place_id uuid,
  expected_revision bigint default null,
  expected_updated_at timestamptz default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_row_revision bigint;
  v_row_updated_at timestamptz;
  v_deleted_count integer := 0;
begin
  if v_actor is null or not private.rider_saved_place_session_is_active() then
    raise exception using
      errcode = '42501',
      message = 'Unauthorized rider session.';
  end if;

  -- Lock the target row FOR UPDATE within this transaction so concurrent edits
  -- cannot race between inspection and DELETE.
  select rsp.revision, rsp.updated_at
    into v_row_revision, v_row_updated_at
  from public.rider_saved_places rsp
  where rsp.id = target_place_id
    and rsp.rider_id = v_actor
  for update;

  if not found then
    return 'not_found';
  end if;

  if expected_revision is not null and expected_revision > 0 then
    if v_row_revision > expected_revision then
      return 'conflict';
    end if;
  elsif expected_updated_at is not null then
    if v_row_updated_at > expected_updated_at then
      return 'conflict';
    end if;
  end if;

  delete from public.rider_saved_places rsp
  where rsp.id = target_place_id
    and rsp.rider_id = v_actor
    and (
      expected_revision is null
      or expected_revision <= 0
      or rsp.revision <= expected_revision
    )
    and (
      (expected_revision is not null and expected_revision > 0)
      or expected_updated_at is null
      or rsp.updated_at <= expected_updated_at
    );

  get diagnostics v_deleted_count = row_count;
  if v_deleted_count > 0 then
    return 'deleted';
  end if;
  return 'conflict';
end;
$$;

revoke all on function public.rider_delete_saved_place_if_unmodified(uuid, bigint, timestamptz)
  from public, anon, authenticated, service_role;
grant execute on function public.rider_delete_saved_place_if_unmodified(uuid, bigint, timestamptz)
  to authenticated;

commit;
