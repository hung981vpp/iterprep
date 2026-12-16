"""Synthetic-only source rehearsal on explicitly disposable loopback PostgreSQL17.

No project .env or provider/Cloud credentials. Not an exact-image or CLI runner test.
"""

import argparse
import hashlib
import importlib.metadata
import io
import json
import os
import subprocess
import sys
import tarfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.parse import urlsplit
from uuid import uuid4

from cloud_rollout_catalog import (
    CATALOG,
    MANIFEST,
    QUERIES,
    ROOT,
    generate,
    source_scope,
)

REVISION = "c09bb7e4609b03d8a1ef2548515ea0ba39ff66e5"


def validate_target(dsn, disposable):
    t = urlsplit(dsn)
    if (
        not disposable
        or t.scheme != "postgresql"
        or t.hostname != "127.0.0.1"
        or t.port != 55434
        or t.path != "/postgres"
        or t.username != "postgres"
        or t.password is not None
        or t.query
        or t.fragment
    ):
        raise ValueError("Only disposable credential-free 127.0.0.1:55434/postgres accepted")


def export_source(output):
    raw = subprocess.check_output(
        ["git", "archive", REVISION, "backend/app", "backend/tests/integration"],
        cwd=ROOT,
    )
    snapshot = output / "source"
    with tarfile.open(fileobj=io.BytesIO(raw)) as archive:
        for member in archive.getmembers():
            if member.isfile() and Path(member.name).suffix in (".py", ".crt"):
                path = snapshot / member.name
                if snapshot.resolve() not in path.resolve().parents:
                    raise ValueError("Unsafe source archive")
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(archive.extractfile(member).read())
    return snapshot


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    data = (json.dumps(value, indent=2, sort_keys=True, default=str) + "\n").encode()
    path.write_bytes(data)
    return hashlib.sha256(path.read_bytes()).hexdigest()


def worker(args):
    import psycopg
    from psycopg.rows import dict_row
    from psycopg_pool import ConnectionPool

    snapshot = args.output / "source"
    os.chdir(snapshot)
    sys.path[:0] = [
        str(snapshot / "backend"),
        str(snapshot / "backend/tests/integration"),
    ]
    from ai_fixture import chunks, question, request
    from fastapi.testclient import TestClient
    from learning_fixture import make_plan, setup_learning

    from app.content.repository import CareerRepository
    from app.core.database import DatabaseUnavailable, ModuleDatabase, _check_module_connection
    from app.core.settings import Settings
    from app.identity.dependencies import get_current_user
    from app.identity.principal import Principal
    from app.identity.repository import PostgresAccountRepository
    from app.main import create_app

    class Bridge:
        def __init__(self):
            self.connection = psycopg.connect(args.dsn, autocommit=True, row_factory=dict_row)

        def execute(self, sql, params=()):
            return self.connection.execute(sql, params if params else None, prepare=False)

        def scalar(self, sql, params=()):
            return self.execute(sql, params).fetchone()["id"]

    class Restricted(ModuleDatabase):
        def __init__(self, bridge, role="tn_assessment"):
            self.role = role
            self.pool = ConnectionPool(
                args.dsn,
                min_size=0,
                max_size=3,
                open=True,
                kwargs={
                    "user": role + "_api",
                    "autocommit": True,
                    "row_factory": dict_row,
                    "prepare_threshold": None,
                },
                configure=lambda c: _check_module_connection(c, role + "_api", role),
            )
            pools.append(self.pool)

    db, pools = Bridge(), []
    report = {
        "label": "SYNTHETIC_ISOLATED_SOURCE_REHEARSAL",
        "source": REVISION,
        "exact_image": "NOT_RUN: Docker engine unavailable",
        "live_provider_calls": 0,
        "hosted_connections": 0,
        "stages": [],
    }
    m = json.loads(MANIFEST.read_text())

    def blob(path, commit=m["approved_source_commit"]):
        return subprocess.check_output(["git", "show", commit + ":" + path], cwd=ROOT)

    def catalog():
        return {
            name: sorted(db.execute(sql).fetchall(), key=lambda r: r["key"])
            for name, sql in QUERIES.items()
        }

    def history():
        return [
            r["version"]
            for r in db.execute(
                "select version from supabase_migrations.schema_migrations order by version"
            ).fetchall()
        ]

    def record(version):
        db.execute("insert into supabase_migrations.schema_migrations values(%s)", (version,))

    try:
        assert db.scalar("select current_setting('server_version_num')::integer/10000 as id") == 17
        assert not db.scalar("select count(*) as id from pg_namespace where nspname='app_private'")
        db.execute("""create role anon;create role authenticated;create role service_role bypassrls;
          create schema auth;create table auth.users(id uuid primary key,
          raw_user_meta_data jsonb default '{}');
          create function auth.uid() returns uuid language sql stable as
          $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
          grant usage on schema auth to anon,authenticated;
          create schema supabase_migrations;
          create table supabase_migrations.schema_migrations(version text primary key);""")
        paths = (
            subprocess.check_output(
                [
                    "git",
                    "ls-tree",
                    "-r",
                    "--name-only",
                    REVISION,
                    "supabase/migrations",
                ],
                cwd=ROOT,
            )
            .decode()
            .splitlines()
        )
        assert len(paths) == 18
        for path in paths:
            assert blob(path, REVISION) == blob(path)
            db.execute(blob(path, REVISION).decode())
            record(Path(path).name.split("_", 1)[0])
        # Before synthetic fixtures; source-derived metadata only, no business data captured.
        baseline_catalog = catalog()

        def execute_blocks(text):
            tested = 0
            for part in text.split("-- BLOCK ")[1:]:
                for command in part[part.index("begin isolation") :].split(";"):
                    if not command.strip():
                        continue
                    cur = db.execute(command)
                    if cur.description:
                        for row in cur.fetchall():
                            if "mismatch_count" in row:
                                assert row["mismatch_count"] == 0, row
                            if "missing" in row:
                                assert row["missing"] == row["unexpected"] == 0, row
                            if "read_only" in row:
                                assert row["read_only"] == "on", row
                            if (
                                "metric" in row
                                and row["metric"] != "ingestion_historical_reservations"
                            ):
                                assert row["count"] == 0, row
                            if "provider_jobs" in row:
                                assert all(v == 0 for v in row.values()), row
                assert db.connection.info.transaction_status == psycopg.pq.TransactionStatus.IDLE
                tested += 1
            return tested

        if CATALOG.exists():
            reference = json.loads(CATALOG.read_text())
            reference["source_scope"] = source_scope()
            report["preflight_blocks_executed"] = execute_blocks(
                generate(reference)["docs/operations/cloud-rollout-preflight.sql"]
            )
        for role in (
            "tn_identity",
            "tn_learning",
            "tn_content",
            "tn_assessment",
            "tn_agents",
            "tn_rag",
        ):
            db.execute(f"alter role {role}_api login")
        e = setup_learning(db, Restricted)
        plan = make_plan(e)
        run_id = db.scalar(
            "select ai_run_id as id from app_private.learning_plans where id=%s",
            (plan["id"],),
        )
        replay_key = uuid4()
        e.learning.materialize(e.user, run_id, replay_key)
        assert len(history()) == 18
        app = create_app(Settings(_env_file=None))
        app.state.account_repository = PostgresAccountRepository(Restricted(db, "tn_identity"))
        app.state.career_repository = CareerRepository(Restricted(db, "tn_learning"))
        app.state.learning_service, app.state.ai_service = e.learning, e.ai
        app.dependency_overrides[get_current_user] = lambda: Principal(
            e.user, uuid4(), None, None, None
        )
        client = TestClient(app)

        def smoke(stage):
            statuses = []
            for url in (
                "/health",
                "/v1/me",
                "/v1/goals",
                "/v1/catalog/roles",
                f"/v1/goals/{e.goal}/plans",
            ):
                response = client.get(url)
                assert response.status_code == 200, (url, response.status_code)
                statuses.append(response.status_code)
            before = db.scalar("select count(*) as id from app_private.learning_plans")
            assert str(e.learning.materialize(e.user, run_id, replay_key)["id"]) == str(plan["id"])
            assert db.scalar("select count(*) as id from app_private.learning_plans") == before
            key = uuid4()
            e.provider.outputs = [question(e, chunks(e), stem="SYNTHETIC PR34 " + stage)]
            job = e.ai.create(e.user, request(e), key)
            done = e.ai.work_once(e.user)
            assert done.status == "SUCCEEDED", done.error_code
            assert e.ai.create(e.user, request(e), key).id == job.id
            with Restricted(db, "tn_identity").transaction(e.user) as c:
                assert not c.execute(
                    "select has_table_privilege(current_user,"
                    "'app_private.question_versions','SELECT') as id"
                ).fetchone()["id"]
            with Restricted(db, "tn_learning").transaction(e.user) as c:
                assert not c.execute(
                    "select has_table_privilege(current_user,"
                    "'app_private.skill_results','UPDATE') as id"
                ).fetchone()["id"]
            report["stages"].append(
                {
                    "stage": stage,
                    "http_statuses": statuses,
                    "receipt_replay": "PASS",
                    "legacy_candidate_sink": "PASS",
                    "restricted_roles": "PASS",
                    "history_count": len(history()),
                }
            )
            print(stage + " compatibility PASS", flush=True)

        smoke("baseline18")
        report["synthetic_auth"] = "HTTP principal fixture; live Supabase JWT/JWKS NOT_RUN"
        report["transport"] = "Disposable local trust authentication; production TLS NOT_RUN"
        for entry in m["migrations"]:
            raw = blob(entry["file"])
            assert hashlib.sha256(raw).hexdigest() == entry["sha256_git_lf"]
            before, prior = catalog(), history()
            prefix = raw.decode().rsplit("commit;", 1)[0]
            try:
                db.execute(prefix)
                if entry["version"] == "20261215041037":
                    # Actual old service blocks on the uncommitted DDL and reaches its 5s timeout.
                    old_job = db.scalar(
                        "select id from app_private.ai_runs order by created_at limit 1"
                    )
                    with ThreadPoolExecutor(max_workers=1) as executor:
                        pending_read = executor.submit(e.ai.get, e.user, old_job)
                        try:
                            pending_read.result(timeout=10)
                            raise AssertionError("DDL should block the old read")
                        except DatabaseUnavailable as error:
                            assert isinstance(error.__cause__, psycopg.errors.QueryCanceled)
                    report["old_api_ddl_timeout"] = (
                        "PASS: five-second DB timeout; health alone remains 200"
                    )
                db.execute("select 1/0")
                raise AssertionError("Fault did not execute")
            except psycopg.errors.DivisionByZero:
                db.execute("rollback")
            assert catalog() == before and history() == prior
            db.execute(raw.decode())
            assert catalog() != before and history() == prior
            record(entry["version"])
            assert history() == prior + [entry["version"]]
            smoke(entry["version"])
            report["stages"][-1].update(
                {
                    "injected_rollback": "PASS",
                    "committed_schema_history_gap_detected": "PASS",
                    "history_reconciled_model": "PASS",
                }
            )
        expected = {
            "label": "SOURCE_DERIVED_METADATA_NO_BUSINESS_DATA",
            "source": m["approved_source_commit"],
            "legacy_source": REVISION,
            "source_scope": source_scope(),
            "database_version": db.scalar("select version() as id"),
            "extensions": db.execute(
                "select extname,extversion from pg_extension order by extname"
            ).fetchall(),
            "baseline": baseline_catalog,
            "final": catalog(),
        }
        assert len(history()) == 24
        report["migration_history_runner"] = (
            "MODELED; Supabase CLI internal-COMMIT atomicity NOT_RUN"
        )
        # Every Dashboard block runs separately with its own read-only transaction.
        # No Cloud access and no context/payloads in this metadata-only artifact.
        dashboard = generate(expected)
        report["postflight_blocks_executed"] = execute_blocks(
            dashboard["docs/operations/cloud-rollout-postflight.sql"]
        )
        report["catalog_sha256"] = write_json(args.output / "expected-catalog.json", expected)
        if args.write_catalog:
            write_json(CATALOG, expected)
        report["database"] = expected["database_version"]
        report["extensions"] = expected["extensions"]
        report["python"] = sys.version.split()[0]
        report["dependency_versions"] = {
            name: importlib.metadata.version(name)
            for name in (
                "psycopg",
                "psycopg-pool",
                "fastapi",
                "pydantic",
                "numpy",
                "scipy",
                "langgraph",
                "openai",
            )
        }
        report["source_dependency_lock"] = (
            "Current local venv; exact old image dependencies NOT_VERIFIED"
        )
        report["result"] = "PASS"
        write_json(args.output / "report.json", report)
    except Exception as error:
        report["result"] = "FAIL"
        report["failure_type"] = type(error).__name__
        write_json(args.output / "report.json", report)
        raise
    finally:
        for pool in pools:
            pool.close()
        db.connection.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dsn", default="postgresql://postgres@127.0.0.1:55434/postgres")
    parser.add_argument("--disposable", action="store_true")
    parser.add_argument("--output", type=Path, default=ROOT / "tmp/pr34-rehearsal")
    parser.add_argument("--write-catalog", action="store_true")
    parser.add_argument("--internal-worker", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    validate_target(args.dsn, args.disposable)
    args.output = args.output.resolve()
    if (ROOT / "tmp").resolve() not in args.output.parents:
        raise ValueError("Rehearsal output must remain under ignored tmp")
    if args.internal_worker:
        worker(args)
        return
    args.output.mkdir(parents=True, exist_ok=True)
    snapshot = export_source(args.output)
    env = {
        k: v
        for k, v in os.environ.items()
        if k.upper() in {"PATH", "SYSTEMROOT", "WINDIR", "TEMP", "TMP", "COMSPEC"}
    }
    env["PYTHONUTF8"] = "1"
    result = subprocess.run(
        [
            sys.executable,
            str(Path(__file__).resolve()),
            "--internal-worker",
            "--disposable",
            "--dsn",
            args.dsn,
            "--output",
            str(args.output),
        ]
        + (["--write-catalog"] if args.write_catalog else []),
        cwd=snapshot,
        env=env,
        check=False,
    )
    raise SystemExit(result.returncode)


if __name__ == "__main__":
    main()
