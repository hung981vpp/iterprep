"""Exercise the actual read-only probe with isolated fake driver/application modules."""

import contextlib
import importlib.util
import io
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest.mock import patch

path = Path(__file__).resolve().parents[1] / "runtime/check_modules.py"
spec = importlib.util.spec_from_file_location("deployment_probe", path)
probe = importlib.util.module_from_spec(spec)
spec.loader.exec_module(probe)
SECRET = "synthetic-driver-secret"


class Connection:
    def __init__(self, login, role, *, ssl=True, wrong_identity=False):
        self.login, self.role = login, role
        self.pgconn = types.SimpleNamespace(ssl_in_use=ssl)
        self.wrong_identity = wrong_identity
        self.sql = []
        self.closed = False

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.closed = True

    def execute(self, sql):
        self.sql.append(sql)
        return self

    def fetchone(self):
        return {
            "login": "postgres" if self.wrong_identity else self.login,
            "capability": self.role,
            "database": "postgres",
            "read_only": "on",
        }


class ModuleProbeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        (root / "certs").mkdir()
        (root / "certs/supabase-prod-ca-2021.crt").write_text("synthetic CA fixture")
        self.connections, self.connect_kwargs, self.role_checks = [], [], []
        self.ssl = True
        self.wrong_identity = False
        self.role_error = False
        self.missing = None
        self.output = io.StringIO()
        modules = {
            name: types.ModuleType(name)
            for name in (
                "app",
                "app.core",
                "app.core.database",
                "app.core.settings",
                "psycopg",
                "psycopg.rows",
            )
        }
        modules["app"].core = modules["app.core"]
        modules["app.core"].database = modules["app.core.database"]
        modules["app.core.database"].__file__ = str(root / "database.py")
        modules["app.core.database"]._check_module_connection = self.check_role
        modules["app.core.settings"].Settings = self.settings
        modules["psycopg"].connect = self.connect
        modules["psycopg.rows"].dict_row = object()
        self.patch = patch.dict(sys.modules, modules)
        self.patch.start()
        self.addCleanup(self.patch.stop)

    def settings(self, **kwargs):
        self.assertEqual(kwargs, {"_env_file": None})
        return types.SimpleNamespace(
            **{
                field: types.SimpleNamespace(
                    get_secret_value=lambda field=field: "" if self.missing == field else SECRET
                )
                for field, *_ in probe.MODULES
            }
        )

    def check_role(self, conn, login, role):
        self.role_checks.append((login, role))
        if self.role_error:
            raise ValueError(SECRET)

    def connect(self, dsn, **kwargs):
        self.assertEqual(dsn, SECRET)
        self.connect_kwargs.append(kwargs)
        _, login, role, _ = probe.MODULES[len(self.connections)]
        conn = Connection(login, role, ssl=self.ssl, wrong_identity=self.wrong_identity)
        self.connections.append(conn)
        return conn

    def run_probe(self):
        with contextlib.redirect_stdout(self.output), contextlib.redirect_stderr(self.output):
            result = probe.main()
        self.assertNotIn(SECRET, self.output.getvalue())
        return result

    def test_all_three_dedicated_logins_use_tls_read_only_and_rollback(self):
        self.assertEqual(self.run_probe(), 0)
        self.assertEqual(len(self.connections), 3)
        self.assertEqual(self.role_checks, [(login, role) for _, login, role, _ in probe.MODULES])
        for conn, kwargs, (_, _, role, table) in zip(
            self.connections, self.connect_kwargs, probe.MODULES, strict=True
        ):
            self.assertEqual(kwargs["sslmode"], "verify-full")
            self.assertIn("default_transaction_read_only=on", kwargs["options"])
            self.assertEqual(kwargs["connect_timeout"], 5)
            self.assertEqual(
                conn.sql,
                [
                    "BEGIN READ ONLY",
                    f"SET LOCAL ROLE {role}",
                    "SELECT session_user AS login, current_user AS capability, "
                    "current_database() AS database, "
                    "current_setting('transaction_read_only') AS read_only",
                    f"SELECT 1 FROM {table} LIMIT 0",
                    "ROLLBACK",
                ],
            )
            self.assertTrue(conn.closed)

    def test_missing_module_configuration_is_failure_not_false_success(self):
        self.missing = "learning_database_url"
        self.assertEqual(self.run_probe(), 1)
        self.assertEqual(len(self.connections), 1)

    def test_driver_role_guard_failure_rolls_back_and_does_not_leak_error(self):
        self.role_error = True
        self.assertEqual(self.run_probe(), 1)
        self.assertEqual(self.connections[0].sql, ["BEGIN READ ONLY", "ROLLBACK"])
        self.assertTrue(self.connections[0].closed)

    def test_wrong_database_identity_is_rejected_and_rolled_back(self):
        self.wrong_identity = True
        self.assertEqual(self.run_probe(), 1)
        self.assertEqual(self.connections[0].sql[-1], "ROLLBACK")

    def test_unencrypted_connection_is_rejected_and_rolled_back(self):
        self.ssl = False
        self.assertEqual(self.run_probe(), 1)
        self.assertEqual(self.connections[0].sql, ["BEGIN READ ONLY", "ROLLBACK"])


if __name__ == "__main__":
    unittest.main()
