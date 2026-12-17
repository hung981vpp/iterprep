from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path
from urllib.parse import parse_qs, urlsplit
from uuid import UUID

from psycopg import Connection, Error
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool, PoolTimeout


class DatabaseUnavailable(Exception):
    pass


def _check_module_connection(connection: Connection, login: str, role: str) -> None:
    """Reject accidental administrator/service credentials before the pool serves requests."""
    row = connection.execute(
        """select current_user as name, r.rolsuper, r.rolbypassrls, r.rolcreaterole,
            r.rolcreatedb, r.rolinherit,
            pg_has_role(current_user, %s, 'SET') as can_set_identity,
            exists(select 1 from pg_auth_members m join pg_roles target on target.oid=m.roleid
                join pg_roles member on member.oid=m.member
                where member.rolname=current_user and target.rolname<>%s) as extra_roles
        from pg_roles r where r.rolname=current_user""",
        (role, role),
    ).fetchone()
    if (
        row is None
        or row["name"] != login
        or not row["can_set_identity"]
        or any(
            row[key]
            for key in (
                "rolsuper",
                "rolbypassrls",
                "rolcreaterole",
                "rolcreatedb",
                "rolinherit",
                "extra_roles",
            )
        )
    ):
        raise DatabaseUnavailable("Module runtime requires its restricted database login.")


def _check_identity_connection(connection: Connection) -> None:
    _check_module_connection(connection, "tn_identity_api", "tn_identity")


class ModuleDatabase:
    def __init__(self, database_url: str, *, role: str, max_size: int = 4):
        if role not in (
            "tn_identity",
            "tn_learning",
            "tn_content",
            "tn_assessment",
            "tn_agents",
            "tn_rag",
            "tn_ai_maintenance",
            "tn_operations",
            "tn_ai_policy_operator",
            "tn_provider_admin_worker",
        ):
            raise ValueError("Unsupported API capability")
        self.role = role
        # Server-supplied DSNs may select an isolated development CA. Keep
        # verify-full and the production CA default; never honor sslmode downgrades.
        roots = parse_qs(urlsplit(database_url).query).get("sslrootcert", [])
        if len(roots) > 1:
            raise ValueError("Specify exactly one database CA file")
        ca = roots[0] if roots else str(Path(__file__).parent / "certs/supabase-prod-ca-2021.crt")
        if not Path(ca).is_file():
            raise ValueError("Database CA file is unavailable")
        self.pool = ConnectionPool(
            database_url,
            min_size=0,
            max_size=max_size,
            max_waiting=16,
            timeout=5,
            open=False,
            name=role,
            kwargs={
                "autocommit": True,
                "row_factory": dict_row,
                "connect_timeout": 5,
                "prepare_threshold": None,
                "application_name": f"tn247-{role}",
                "sslmode": "verify-full",
                "sslrootcert": ca,
            },
            configure=lambda connection: _check_module_connection(connection, f"{role}_api", role),
        )

    def open(self) -> None:
        self.pool.open()

    def close(self) -> None:
        self.pool.close()

    @contextmanager
    def transaction(self, user_id: UUID | None, *, read_only: bool = False) -> Iterator[Connection]:
        try:
            with self.pool.connection() as connection, connection.transaction():
                if read_only:
                    connection.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
                # Both role and user context end on commit OR rollback; no pooled identity leakage.
                connection.execute(f"SET LOCAL ROLE {self.role}")  # Fixed allowlisted capability.
                connection.execute(
                    "select set_config('request.jwt.claim.sub', %s, true)",
                    (str(user_id) if user_id is not None else "",),
                )
                connection.execute("SET LOCAL statement_timeout = '5s'")
                yield connection
        except (Error, PoolTimeout) as error:
            # Error text/connection strings are deliberately not returned to the HTTP layer.
            raise DatabaseUnavailable from error


class IdentityDatabase(ModuleDatabase):
    def __init__(self, database_url: str, *, max_size: int = 4):
        super().__init__(database_url, role="tn_identity", max_size=max_size)
