from dataclasses import dataclass
from typing import Literal, Protocol
from uuid import UUID

from app.core.database import IdentityDatabase

ApplicationRole = Literal["learner", "expert", "admin"]


@dataclass(frozen=True)
class AccountRecord:
    id: UUID
    display_name: str
    account_status: Literal["ACTIVE", "LOCKED"]
    roles: tuple[ApplicationRole, ...]


class AccountRepository(Protocol):
    def get(self, user_id: UUID) -> AccountRecord | None: ...
    def update_name(self, user_id: UUID, display_name: str) -> AccountRecord | None: ...


class PostgresAccountRepository:
    def __init__(self, database: IdentityDatabase):
        self.database = database

    def get(self, user_id: UUID) -> AccountRecord | None:
        with self.database.transaction(user_id) as connection:
            profile = connection.execute(
                "select id, display_name, account_status from public.profiles where id=%s",
                (user_id,),
            ).fetchone()
            if profile is None:
                return None
            roles = connection.execute(
                "select role_code from app_private.user_roles where user_id=%s order by role_code",
                (user_id,),
            ).fetchall()
            return AccountRecord(
                id=profile["id"],
                display_name=profile["display_name"],
                account_status=profile["account_status"],
                roles=tuple(row["role_code"] for row in roles),
            )

    def update_name(self, user_id: UUID, display_name: str) -> AccountRecord | None:
        with self.database.transaction(user_id) as connection:
            record = connection.execute(
                "select id,display_name,account_status from public.profiles where id=%s for update",
                (user_id,),
            ).fetchone()
            if record is None:
                # FOR UPDATE applies UPDATE policies too, which exclude LOCKED rows.
                record = connection.execute(
                    "select id,display_name,account_status from public.profiles where id=%s",
                    (user_id,),
                ).fetchone()
                if record is None:
                    return None
            if record["account_status"] == "ACTIVE":
                updated = connection.execute(
                    "update public.profiles set display_name=%s where id=%s "
                    "returning id,display_name,account_status",
                    (display_name, user_id),
                ).fetchone()
                if updated is not None:
                    record = updated
                    connection.execute(
                        """insert into app_private.audit_events
                        (actor_user_id,action,entity_type,entity_id,outcome)
                        values(%s,'profile.rename','profiles',%s,'SUCCESS')""",
                        (user_id, user_id),
                    )
                else:
                    record = connection.execute(
                        "select id,display_name,account_status from public.profiles where id=%s",
                        (user_id,),
                    ).fetchone()
                    if record is None:
                        return None
            roles = connection.execute(
                "select role_code from app_private.user_roles where user_id=%s order by role_code",
                (user_id,),
            ).fetchall()
            return AccountRecord(
                record["id"],
                record["display_name"],
                record["account_status"],
                tuple(r["role_code"] for r in roles),
            )
