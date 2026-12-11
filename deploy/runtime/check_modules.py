"""Run via docker exec stdin; no monorepo, host dependencies or credential output."""

from pathlib import Path

MODULES = (
    ("database_url", "tn_identity_api", "tn_identity", "public.profiles"),
    ("learning_database_url", "tn_learning_api", "tn_learning", "app_private.learner_goals"),
    ("content_database_url", "tn_content_api", "tn_content", "app_private.career_roles"),
)


def main() -> int:
    try:
        from psycopg import connect
        from psycopg.rows import dict_row

        import app.core.database as database_module
        from app.core.settings import Settings

        settings = Settings(_env_file=None)
        ca = Path(database_module.__file__).parent / "certs/supabase-prod-ca-2021.crt"
        if not ca.is_file():
            raise ValueError("Missing CA")
        for field, login, role, table in MODULES:
            dsn = getattr(settings, field).get_secret_value()
            if not dsn:
                raise ValueError("Missing module configuration")
            with connect(
                dsn,
                autocommit=True,
                row_factory=dict_row,
                connect_timeout=5,
                prepare_threshold=None,
                sslmode="verify-full",
                sslrootcert=str(ca),
                application_name="iterprep-deployment-readonly-check",
                options="-c default_transaction_read_only=on -c statement_timeout=5000",
            ) as conn:
                conn.execute("BEGIN READ ONLY")
                try:
                    database_module._check_module_connection(conn, login, role)
                    if not conn.pgconn.ssl_in_use:
                        raise ValueError("TLS not active")
                    conn.execute(f"SET LOCAL ROLE {role}")  # Fixed capability allowlist above.
                    row = conn.execute(
                        "SELECT session_user AS login, current_user AS capability, "
                        "current_database() AS database, "
                        "current_setting('transaction_read_only') AS read_only"
                    ).fetchone()
                    if row != {
                        "login": login,
                        "capability": role,
                        "database": "postgres",
                        "read_only": "on",
                    }:
                        raise ValueError("Unexpected database identity")
                    conn.execute(f"SELECT 1 FROM {table} LIMIT 0")
                finally:
                    conn.execute("ROLLBACK")
            print(f"{role}: PASS (restricted login, TLS, READ ONLY, SELECT, rollback)")
    except Exception:  # noqa: BLE001 - security boundary: driver/settings errors may contain DSNs.
        print("DATABASE MODULE CHECK FAILED (details suppressed)")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
