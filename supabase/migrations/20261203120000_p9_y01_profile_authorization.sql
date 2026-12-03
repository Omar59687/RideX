begin;

-- Profile reads remain self-scoped, including the minimal blocked-account
-- state needed by ProfileService to restore SessionState.blocked. Mutations are
-- available only to the current non-blocked owner. SECURITY DEFINER Admin RPCs
-- continue to perform their existing trusted changes as the function owner.
drop policy if exists users_select_own on public.users;
create policy users_select_own
on public.users
for select
to authenticated
using (auth.uid() is not null and auth.uid() = id);

drop policy if exists rider_profiles_select_own on public.rider_profiles;
create policy rider_profiles_select_own
on public.rider_profiles
for select
to authenticated
using (auth.uid() is not null and auth.uid() = user_id);

drop policy if exists driver_profiles_select_own on public.driver_profiles;
create policy driver_profiles_select_own
on public.driver_profiles
for select
to authenticated
using (auth.uid() is not null and auth.uid() = user_id);

drop policy if exists users_update_own_safe_fields on public.users;
create policy users_update_own_safe_fields
on public.users
for update
to authenticated
using (
  auth.uid() is not null
  and auth.uid() = id
  and is_blocked = false
)
with check (
  auth.uid() is not null
  and auth.uid() = id
  and is_blocked = false
);

comment on policy users_select_own on public.users is
  'A session may read only its own row so auth restoration can determine blocked state.';
comment on policy users_update_own_safe_fields on public.users is
  'A non-blocked authenticated owner may update only granted safe profile columns.';

commit;
