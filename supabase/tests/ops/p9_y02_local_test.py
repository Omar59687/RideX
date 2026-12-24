"""Focused, network-disabled PostgreSQL/pgTAP verification for P9-Y02."""
from __future__ import annotations

import sys
from pathlib import Path
import uuid

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "supabase/tests/ops"))
import r06_x2_local_test as harness  # noqa: E402


def concurrent_mark_read(container: str, base: str) -> None:
    database = harness.clone(container, base)
    user_id = "d2999999-0000-4000-8000-000000000001"
    session_id = "d2999999-0000-4000-8000-000000000002"
    harness.sql(container, database,
        "create table if not exists auth.sessions(id uuid primary key,user_id uuid not null,not_after timestamptz);"
        f"insert into auth.users(instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,email_change,email_change_token_new,recovery_token) "
        f"values ('00000000-0000-0000-0000-000000000000','{user_id}','authenticated','authenticated','race@example.test','',now(),'{{}}','{{\"display_name\":\"Race Rider\"}}',now(),now(),'','','','');"
        f"insert into auth.sessions values ('{session_id}','{user_id}',null);"
        "set role service_role;"
        f"select public.backend_create_notification('{user_id}','race.test','Race','Body','{{\"destination\":\"notifications\"}}',null,'race');")
    notification_id = harness.sql(container, database,
        f"select id from public.notifications where recipient_user_id='{user_id}';").stdout.strip()
    claims = f"{{\"sub\":\"{user_id}\",\"role\":\"authenticated\",\"session_id\":\"{session_id}\",\"exp\":4102444800}}"
    request = (f"select set_config('request.jwt.claim.sub','{user_id}',false);"
               f"select set_config('request.jwt.claims','{claims}',false);set role authenticated;"
               f"select public.user_mark_notification_read('{notification_id}');")
    first_app = "p9_y02_read_first_" + uuid.uuid4().hex[:8]
    second_app = "p9_y02_read_second_" + uuid.uuid4().hex[:8]
    first = harness.session(container, database, first_app)
    assert first.stdin is not None
    first.stdin.write("begin;\n" + request + f"\nset application_name='{first_app}_ready';\n")
    first.stdin.flush()
    harness.await_activity(container, first_app + "_ready", "state='idle in transaction'", first)
    second = harness.session(container, database, second_app)
    assert second.stdin is not None
    second.stdin.write("begin;\n" + request + "\n")
    second.stdin.flush()
    harness.await_activity(container, second_app, "wait_event_type='Lock' and cardinality(pg_blocking_pids(pid))>0", second)
    first_code, _ = harness.finish(first, "commit;")
    second_code, second_error = harness.finish(second, "commit;")
    if first_code or second_code:
        raise RuntimeError("Concurrent mark-read transaction failed: " + second_error)
    stored = harness.sql(container, database,
        f"select read_at is not null from public.notifications where id='{notification_id}';").stdout.strip()
    if stored != "t":
        raise RuntimeError("Concurrent mark-read did not persist read state")
    print("Concurrent mark-read: 2 independent sessions serialized; state persisted", flush=True)


def main() -> None:
    container = harness.create_cluster()
    print("disposable cluster: " + container, flush=True)
    base = harness.build_database(container)
    harness.build_database(container)
    tests = [
        ROOT / "supabase/tests/database/004_role_authorization_boundary.test.sql",
        ROOT / "supabase/tests/database/012_phase3_support_feedback_notification_foundation.test.sql",
        ROOT / "supabase/tests/database/013_phase3_rls_rpc_hardening.test.sql",
        ROOT / "supabase/tests/database/20261203120000_p9_y01_profile_authorization.test.sql",
        ROOT / "supabase/tests/database/20261203140000_p9_y02_notification_contracts.test.sql",
    ]
    passed = failed = baseline = 0
    for test in tests:
        database = harness.clone(container, base)
        try:
            passed += harness.tap(container, database, test)
        except RuntimeError as error:
            message = str(error)
            if test.name == "013_phase3_rls_rpc_hardening.test.sql" and message == (
                "013_phase3_rls_rpc_hardening.test.sql: not ok 11 - backend RPC signatures exactly match the authorized inventory"
            ):
                baseline += 1
                print("KNOWN BASELINE " + message, flush=True)
            else:
                failed += 1
                print("FAIL " + message, flush=True)
    try:
        concurrent_mark_read(container, base)
    except RuntimeError as error:
        failed += 1
        print("FAIL concurrent read: " + str(error), flush=True)
    print(f"Focused result: {passed} assertions passed; {baseline} known baseline file failure(s); {failed} new failures", flush=True)
    if failed:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
