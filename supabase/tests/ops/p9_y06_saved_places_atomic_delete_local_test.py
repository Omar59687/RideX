"""Exercise an update racing the Saved Places delete on local Supabase only.

Run after `supabase db reset` and `supabase start`:
  python supabase/tests/ops/p9_y06_saved_places_atomic_delete_local_test.py

The test is pinned to the local `supabase_db_ridex` Docker container and never
accepts a remote database URL.
"""

from __future__ import annotations

import subprocess
import time


CONTAINER = "supabase_db_ridex"
OWNER = "a7000000-0000-4000-8000-000000000301"
SESSION = "a7000000-0000-4000-8000-000000000302"
PLACE = "a7000000-0000-4000-8000-000000000303"
EMAIL = "saved-place-concurrency@ridex.test"


def psql(sql: str, *, timeout: float = 15) -> str:
    result = subprocess.run(
        [
            "docker", "exec", "-i", CONTAINER, "psql", "-X", "-qAt",
            "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "postgres",
        ],
        input=sql,
        text=True,
        capture_output=True,
        timeout=timeout,
        check=False,
    )
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or result.stdout.strip())
    return result.stdout.strip()


def jwt_setup() -> str:
    return f"""
    set local role authenticated;
    select set_config('request.jwt.claim.sub', '{OWNER}', true);
    select set_config('request.jwt.claim.role', 'authenticated', true);
    select set_config('request.jwt.claims',
      '{{"sub":"{OWNER}","role":"authenticated","session_id":"{SESSION}","exp":4102444800}}', true);
    """


def main() -> None:
    names = subprocess.run(
        ["docker", "ps", "--format", "{{.Names}}"],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.splitlines()
    if CONTAINER not in names:
        raise RuntimeError(
            "Local Supabase container supabase_db_ridex is not running; "
            "start the local stack first."
        )

    psql(f"""
    delete from auth.users where id = '{OWNER}';
    drop trigger if exists heritage_saved_place_race_pause on public.rider_saved_places;
    drop function if exists private.heritage_saved_place_race_pause();
    insert into auth.users (
      instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, email_change, email_change_token_new, recovery_token
    ) values (
      '00000000-0000-0000-0000-000000000000', '{OWNER}',
      'authenticated', 'authenticated', '{EMAIL}', '', now(),
      '{{"provider":"email","providers":["email"]}}', '{{}}', now(), now(), '', '', '', ''
    );
    insert into auth.sessions(id, user_id) values ('{SESSION}', '{OWNER}');
    insert into public.rider_saved_places(id, rider_id, label, kind, location)
    values ('{PLACE}', '{OWNER}', 'Before concurrent edit', 'bookmark',
      '{{"latitude":31.95,"longitude":35.91,"address":"Amman"}}');
    create function private.heritage_saved_place_race_pause()
    returns trigger language plpgsql set search_path = '' as $$
    begin
      perform pg_sleep(2);
      return new;
    end;
    $$;
    create trigger heritage_saved_place_race_pause
      before update on public.rider_saved_places
      for each row when (new.id = '{PLACE}'::uuid)
      execute function private.heritage_saved_place_race_pause();
    """)

    updater_sql = f"""
    begin;
    {jwt_setup()}
    /* ridex_saved_place_revision_race */
    select public.rider_upsert_saved_place(
      '{PLACE}', 'Concurrent newer edit', 'bookmark'::public.saved_place_kind,
      '{{"latitude":31.95,"longitude":35.91,"address":"Amman"}}', null, null
    );
    commit;
    """
    updater = subprocess.Popen(
        [
            "docker", "exec", "-i", CONTAINER, "psql", "-X", "-qAt",
            "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "postgres",
        ],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    try:
        assert updater.stdin is not None
        updater.stdin.write(updater_sql)
        updater.stdin.close()
        updater.stdin = None

        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            in_trigger = psql("""
              select count(*) > 0
              from pg_stat_activity
              where datname = current_database()
                and query like '%ridex_saved_place_revision_race%'
                and wait_event = 'PgSleep';
            """)
            if in_trigger == "t":
                break
            if updater.poll() is not None:
                out, err = updater.communicate()
                raise RuntimeError(f"Concurrent update exited early: {out} {err}")
            time.sleep(0.05)
        else:
            raise RuntimeError("Could not observe concurrent update holding row lock")

        delete_result = psql(f"""
          begin;
          {jwt_setup()}
          select public.rider_delete_saved_place_if_unmodified('{PLACE}', 1, null);
          commit;
        """, timeout=15)
        out, err = updater.communicate(timeout=15)
        if updater.returncode:
            raise RuntimeError(f"Concurrent update failed: {out} {err}")
        row = psql(
            f"select label || ':' || revision from public.rider_saved_places "
            f"where id = '{PLACE}';"
        )
        if delete_result.splitlines()[-1] != "conflict":
            raise AssertionError(f"Expected conflict, got {delete_result!r}")
        if row != "Concurrent newer edit:2":
            raise AssertionError(f"Concurrent edit was not preserved: {row!r}")
        print("PASS: concurrent server update wins atomic delete race; revision=2")
    finally:
        if updater.poll() is None:
            updater.kill()
            updater.communicate()
        psql(f"""
          drop trigger if exists heritage_saved_place_race_pause on public.rider_saved_places;
          drop function if exists private.heritage_saved_place_race_pause();
          delete from auth.users where id = '{OWNER}';
        """)


if __name__ == "__main__":
    main()
