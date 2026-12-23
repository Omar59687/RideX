begin;

alter table public.users add column rider_avatar_path text;
alter table public.users add constraint users_rider_avatar_path_valid check (
  rider_avatar_path is null or rider_avatar_path ~
    ('^' || id::text || '/[0-9a-f]{32}[.]jpg$')
);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('rider-avatars', 'rider-avatars', false, 1048576, array['image/jpeg']);

create policy rider_avatar_insert on storage.objects for insert to authenticated
with check (
  bucket_id = 'rider-avatars'
  and (select private.rider_saved_place_session_is_active())
  and owner_id = (select auth.uid()::text)
  and name ~ ('^' || (select auth.uid()::text) || '/[0-9a-f]{32}[.]jpg$')
);

create policy rider_avatar_select on storage.objects for select to authenticated
using (
  bucket_id = 'rider-avatars'
  and (select private.rider_saved_place_session_is_active())
  and owner_id = (select auth.uid()::text)
  and name ~ ('^' || (select auth.uid()::text) || '/[0-9a-f]{32}[.]jpg$')
);

create policy rider_avatar_delete on storage.objects for delete to authenticated
using (
  bucket_id = 'rider-avatars'
  and (select private.rider_saved_place_session_is_active())
  and owner_id = (select auth.uid()::text)
  and name ~ ('^' || (select auth.uid()::text) || '/[0-9a-f]{32}[.]jpg$')
  and not exists (
    select 1 from public.users u
    where u.id = (select auth.uid()) and u.rider_avatar_path = name
  )
);

create function public.rider_set_avatar_path(expected_path text, next_path text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.rider_saved_place_session_is_active() then
    raise exception using errcode = '42501', message = 'Active Rider session required';
  end if;

  if next_path is not null and (
    next_path !~ ('^' || auth.uid()::text || '/[0-9a-f]{32}[.]jpg$')
    or not exists (
      select 1 from storage.objects o
      where o.bucket_id = 'rider-avatars' and o.name = next_path
        and o.owner_id = auth.uid()::text
        and o.metadata->>'mimetype' = 'image/jpeg'
        and (o.metadata->>'size')::bigint between 1 and 1048576
    )
  ) then
    raise exception using errcode = '22023', message = 'Invalid avatar object';
  end if;

  update public.users
  set rider_avatar_path = next_path, photo_url = null
  where id = auth.uid() and role = 'rider' and not is_blocked
    and rider_avatar_path is not distinct from expected_path;
  return found;
end;
$$;

revoke all on function public.rider_set_avatar_path(text, text) from public, anon;
grant execute on function public.rider_set_avatar_path(text, text) to authenticated;

commit;
