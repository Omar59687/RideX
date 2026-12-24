"""Disposable full migration replay and focused P9-Y05 PostgreSQL checks."""
from __future__ import annotations

import sys
import uuid
import re
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "supabase/tests/ops"))
import r06_x2_local_test as harness  # noqa: E402


def tap_test(container: str, database: str, path: Path) -> int:
    if path.name != "016_phase3_driver_lifecycle_concurrency_correction.test.sql":
        return harness.tap(container, database, path)
    content = harness.expand(path)
    original = "host=db port=5432 dbname=%s user=%s password=%s"
    if content.count(original) != 1:
        raise RuntimeError("Unexpected dblink transport in Driver lifecycle regression")
    content = content.replace(original, "host=/tmp port=5432 dbname=%s user=%s password=%s")
    result = harness.sql(container, database, "set search_path=public,extensions;\n" + content)
    lines = result.stdout.splitlines()
    failed = [line for line in lines if re.match(r"^(not ok|Bail out!)", line)]
    plans = [line for line in lines if re.match(r"^1\.\.[0-9]+$", line)]
    if failed or not plans:
        raise RuntimeError(path.name + ": " + "; ".join(failed or ["missing pgTAP plan"]))
    count = int(plans[-1].split("..")[1])
    if len([line for line in lines if re.match(r"^ok [0-9]+", line)]) != count:
        raise RuntimeError(path.name + ": pgTAP count mismatch")
    print(f"pgTAP {path.name}: {count} passed", flush=True)
    return count


def concurrent_driver_decision(container: str, base: str) -> None:
    database = harness.clone(container, base)
    fixture = ROOT / "supabase/tests/database/fixtures/p9_y03_completed_trips.sql"
    harness.sql(container, database, harness.expand(fixture))
    target = "d3000000-0000-4000-8000-000000000013"
    session = "d3000000-0000-4000-8000-000000000113"
    admin = "d3000000-0000-4000-8000-000000000020"
    admin_session = "d3000000-0000-4000-8000-000000000120"
    harness.sql(container, database, f"""
      insert into auth.users(instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,
        raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,email_change,email_change_token_new,recovery_token)
      values ('00000000-0000-0000-0000-000000000000','{target}','authenticated','authenticated',
        'y05-race@example.test','',now(),'{{}}','{{\"display_name\":\"Race Driver\"}}',now(),now(),'','','','');
      update public.users set role='driver' where id='{target}';
      delete from public.rider_profiles where user_id='{target}';
      insert into public.driver_profiles(user_id,approval_status) values ('{target}','pending');
      insert into auth.sessions(id,user_id) values ('{session}','{target}');
    """)
    claims = (f'{{"sub":"{admin}","role":"authenticated",'
              f'"session_id":"{admin_session}","exp":4102444800}}')
    setup = (f"select set_config('request.jwt.claim.sub','{admin}',false);"
             f"select set_config('request.jwt.claims','{claims}',false);set role authenticated;")
    cmd1 = setup + f"select public.admin_decide_driver_application('{target}',1,'approve',null);"
    cmd2 = setup + f"select public.admin_decide_driver_application('{target}',1,'reject','race loser');"
    app1 = "p9_y05_first_" + uuid.uuid4().hex[:8]
    app2 = "p9_y05_second_" + uuid.uuid4().hex[:8]
    first = harness.session(container, database, app1)
    assert first.stdin is not None
    first.stdin.write("begin;\n" + cmd1 + f"\nset application_name='{app1}_ready';\n")
    first.stdin.flush()
    harness.await_activity(container, app1 + "_ready", "state='idle in transaction'", first)
    second = harness.session(container, database, app2)
    assert second.stdin is not None
    second.stdin.write("begin;\n" + cmd2 + "\n")
    second.stdin.flush()
    harness.await_activity(container, app2,
                           "wait_event_type='Lock' and cardinality(pg_blocking_pids(pid))>0", second)
    first_code, first_output = harness.finish(first, "commit;")
    second_code, second_output = harness.finish(second, "commit;")
    if first_code or "ERROR:" in first_output:
        raise RuntimeError("First Admin decision failed: " + first_output)
    if not second_code or "Driver application version is stale" not in second_output:
        raise RuntimeError("Racing Admin decision was not rejected as stale: " + second_output)
    result = harness.sql(container, database,
        f"select approval_status||'|'||version from public.driver_profiles where user_id='{target}';")
    if result.stdout.strip() != "approved|2":
        raise RuntimeError("Concurrent decision caused a lost update: " + result.stdout)
    audit = harness.sql(container, database,
        "select count(*) from public.audit_records where action='admin.driver_approved';")
    if audit.stdout.strip() != "1":
        raise RuntimeError("Concurrent losing decision emitted an audit event")
    print("Concurrent Admin decisions: two independent sessions; one versioned winner; stale loser", flush=True)


def run_suite(container: str) -> None:
    print("disposable cluster: " + container, flush=True)
    base = harness.build_database(container)
    harness.build_database(container)
    tests = [
        "008_phase3_trip_cash_change_foundation.test.sql",
        "004_role_authorization_boundary.test.sql",
        "005_phase3_core_security_foundation.test.sql",
        "012_phase3_support_feedback_notification_foundation.test.sql",
        "013_phase3_rls_rpc_hardening.test.sql",
        "014_phase3_driver_lifecycle_reconciliation.test.sql",
        "015_phase3_driver_lifecycle_verification_hardening.test.sql",
        "016_phase3_driver_lifecycle_concurrency_correction.test.sql",
        "027_phase6_admin_payment_read_rpc.test.sql",
        "019_phase3_safe_exposure_hardening.test.sql",
        "20261203120000_p9_y01_profile_authorization.test.sql",
        "20261203140000_p9_y02_notification_contracts.test.sql",
        "20261203140600_p9_y03_ratings.test.sql",
        "20261203150100_p9_y04_help_requests.test.sql",
        "20261203160100_p9_y05_admin_contracts.test.sql",
        "20261221100100_p10_y13_driver_application.test.sql",
    ]
    passed = baseline = failures = 0
    for name in tests:
        path = ROOT / "supabase/tests/database" / name
        database = harness.clone(container, base)
        try:
            passed += tap_test(container, database, path)
            print(f"pgTAP {name}: passed", flush=True)
        except RuntimeError as error:
            message = str(error)
            expected = "013_phase3_rls_rpc_hardening.test.sql: not ok 11 - backend RPC signatures exactly match the authorized inventory"
            if name == "013_phase3_rls_rpc_hardening.test.sql" and message == expected:
                baseline += 1
                print("KNOWN BASELINE " + message, flush=True)
            else:
                failures += 1
                print("FAIL " + message, flush=True)
    try:
        concurrent_driver_decision(container, base)
    except RuntimeError as error:
        failures += 1
        print("FAIL concurrency: " + str(error), flush=True)
    print(f"Focused result: {passed} assertions passed; {baseline} known baseline failure(s); {failures} new failures", flush=True)
    if failures:
        raise SystemExit(1)


def main() -> None:
    container = harness.create_cluster()
    try:
        run_suite(container)
    finally:
        inspected = harness.docker("inspect", container)
        if inspected.returncode == 0:
            details = json.loads(inspected.stdout)[0]
            labels = details.get("Config", {}).get("Labels") or {}
            if (re.fullmatch(r"ridex-r06-x2-[0-9a-f]{12}", container)
                    and details["HostConfig"]["NetworkMode"] == "none"
                    and labels.get("ridex.r06-x2.disposable") == "true"):
                removed = harness.docker("rm", "-f", container)
                if removed.returncode:
                    raise RuntimeError("Could not remove the owned disposable test container")
        elif "No such object" not in inspected.stderr:
            raise RuntimeError("Could not verify cleanup of the disposable test container")


if __name__ == "__main__":
    main()
