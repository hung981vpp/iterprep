"""Disposable PostgreSQL test adapter over a stdio-only PGlite bridge."""

import json
import shutil
import subprocess
from contextlib import contextmanager
from datetime import date, datetime
from pathlib import Path
from uuid import UUID

import psycopg
from psycopg.types.json import Jsonb

from app.core.database import DatabaseUnavailable

ROOT = Path(__file__).resolve().parents[3]


class Bridge:
    def __init__(self):
        self.process = subprocess.Popen(
            [shutil.which("node"), str(ROOT / "supabase/checks/backend-bridge.mjs")],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
        )
        self.request({"init": True})
        self.fail_audit = False

    def request(self, request):
        self.process.stdin.write(json.dumps(request) + "\n")
        self.process.stdin.flush()
        result = json.loads(self.process.stdout.readline())
        if "error" in result:
            raise psycopg.errors.lookup(result.get("code") or "XX000")(result["error"])
        return result["rows"]

    def execute(self, sql, params=()):
        if self.fail_audit and "insert into app_private.audit_events" in sql:
            raise psycopg.errors.CheckViolation("Injected audit failure")
        for index in range(len(params)):
            sql = sql.replace("%s", f"${index + 1}", 1)
        values = [
            p.obj
            if isinstance(p, Jsonb)
            else p.isoformat()
            if isinstance(p, (datetime, date))
            else str(p)
            if isinstance(p, UUID)
            else p
            for p in params
        ]
        rows = self.request({"sql": sql, "params": values})

        class Result:
            def fetchone(self):
                return rows[0] if rows else None

            def fetchall(self):
                return rows

        return Result()

    def scalar(self, sql, params=()):
        return self.execute(sql, params).fetchone()["id"]

    def close(self):
        self.process.stdin.close()
        self.process.wait(timeout=10)
        self.process.stdout.close()
        self.process.stderr.close()


class Database:
    def __init__(self, bridge, role):
        self.bridge, self.role = bridge, role

    @contextmanager
    def transaction(self, user, *, read_only=False):
        self.bridge.execute("begin")
        try:
            if read_only:
                self.bridge.execute("set transaction isolation level repeatable read read only")
            self.bridge.execute(f"set local role {self.role}")
            self.bridge.execute(
                "select set_config('request.jwt.claim.sub', %s, true)", (str(user),)
            )
            yield self.bridge
            self.bridge.execute("commit")
        except Exception as e:
            self.bridge.execute("rollback")
            if isinstance(e, psycopg.Error):
                raise DatabaseUnavailable from e
            raise
