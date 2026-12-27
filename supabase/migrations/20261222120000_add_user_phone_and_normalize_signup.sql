begin;

-- Add optional normalized Jordan mobile phone number to public.users.
alter table public.users
  add column if not exists phone text;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'users_phone_jordan_e164_check'
      and conrelid = 'public.users'::regclass
  ) then
    alter table public.users
      add constraint users_phone_jordan_e164_check
      check (phone is null or phone ~ '^\+9627[789][0-9]{7}$');
  end if;
end;
$$;

-- Normalize email and persist an optional valid Jordan mobile number from
-- signup metadata. Malformed phone values are ignored instead of failing signup.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  normalized_email text;
  declared_name text;
  declared_phone text;
begin
  normalized_email := lower(btrim(new.email));
  if normalized_email is null or normalized_email = '' then
    raise exception using
      errcode = '22023',
      message = 'Email is required.';
  end if;

  declared_name := btrim(coalesce(new.raw_user_meta_data ->> 'display_name', ''));
  if declared_name = '' then
    declared_name := btrim(split_part(normalized_email, '@', 1));
  end if;
  if declared_name = '' then
    declared_name := 'RideX Rider';
  end if;
  declared_name := left(declared_name, 100);

  declared_phone := nullif(btrim(coalesce(new.raw_user_meta_data ->> 'phone', '')), '');
  if declared_phone is not null
     and declared_phone !~ '^\+9627[789][0-9]{7}$' then
    declared_phone := null;
  end if;

  insert into public.users (
    id,
    role,
    display_name,
    email,
    phone
  )
  values (
    new.id,
    'rider',
    declared_name,
    normalized_email,
    declared_phone
  );

  insert into public.rider_profiles (user_id)
  values (new.id);

  return new;
end;
$$;

revoke all on function public.handle_new_user() from public, anon, authenticated;

commit;
