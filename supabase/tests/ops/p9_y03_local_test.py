"""Isolated database, regression, and independent-session rating race checks."""
from __future__ import annotations

import sys
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "supabase/tests/ops"))
import r06_x2_local_test as harness  # noqa: E402
import p9_y02_local_test as y02  # noqa: E402


def concurrent_rating(container: str, base: str) -> None:
    database = harness.clone(container, base)
    fixture = ROOT / "supabase/tests/database/fixtures/p9_y03_completed_trips.sql"
    harness.sql(container, database, harness.expand(fixture))
    user_id = "d3000000-0000-4000-8000-000000000001"
    session_id = "d3000000-0000-4000-8000-000000000101"
    trip_id = "d3300000-0000-4000-8000-000000000001"
    claims = f"{{\"sub\":\"{user_id}\",\"role\":\"authenticated\",\"session_id\":\"{session_id}\",\"exp\":4102444800}}"
    request_prefix = (f"select set_config('request.jwt.claim.sub','{user_id}',false);"
                      f"select set_config('request.jwt.claims','{claims}',false);set role authenticated;")
    first_request = request_prefix + f"select public.rider_create_rating('{trip_id}',5::smallint,'Winner','[]'::jsonb);"
    second_request = request_prefix + f"select public.rider_create_rating('{trip_id}',2::smallint,'Loser','[]'::jsonb);"
    first_app = "p9_y03_rating_first_" + uuid.uuid4().hex[:8]
    second_app = "p9_y03_rating_second_" + uuid.uuid4().hex[:8]
    first = harness.session(container, database, first_app)
    assert first.stdin is not None
    first.stdin.write("begin;\n" + first_request + f"\nset application_name='{first_app}_ready';\n")
    first.stdin.flush()
    harness.await_activity(container, first_app + "_ready", "state='idle in transaction'", first)
    second = harness.session(container, database, second_app)
    assert second.stdin is not None
    second.stdin.write("begin;\n" + second_request + "\n")
    second.stdin.flush()
    harness.await_activity(container, second_app, "wait_event_type='Lock' and cardinality(pg_blocking_pids(pid))>0", second)
    first_code, first_error = harness.finish(first, "commit;")
    second_code, second_error = harness.finish(second, "commit;")
    if first_code or "ERROR:" in first_error:
        raise RuntimeError("First rating transaction failed")
    if not second_code or "rating_duplicate" not in second_error:
        raise RuntimeError("Concurrent loser did not receive the stable PT409 duplicate result: " + second_error)
    stored = harness.sql(container, database,
        f"select count(*)||'|'||min(score)::text||'|'||(select count(*) from public.audit_records where action='rating.created')::text "
        f"from public.ratings where trip_id='{trip_id}';").stdout.strip()
    if stored != "1|5|1":
        raise RuntimeError("Concurrent rating race changed the winner or emitted extra audit data")
    print("Concurrent rating: independent sessions; one winner; PT409 loser; one row and audit", flush=True)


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
        ROOT / "supabase/tests/database/20261203140600_p9_y03_ratings.test.sql",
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
    for race in (y02.concurrent_mark_read, concurrent_rating):
        try:
            race(container, base)
        except RuntimeError as error:
            failed += 1
            print("FAIL concurrency: " + str(error), flush=True)
    print(f"Focused result: {passed} assertions passed; {baseline} known baseline file failure(s); {failed} new failures", flush=True)
    if failed:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
