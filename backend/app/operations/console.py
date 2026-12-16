"""Functional console projections and narrow commands over existing module capabilities."""

from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request
from psycopg.types.json import Jsonb
from pydantic import BaseModel, ConfigDict, Field, StrictBool

from app.content.authoring_router import no_store, unavailable
from app.core.database import DatabaseUnavailable
from app.identity.dependencies import CurrentUser

Section = Literal["overview", "accounts", "audit", "imports", "sources", "reports"]
Reason = Literal["ADMINISTRATIVE", "SECURITY", "USER_REQUEST", "QUALITY", "OUTDATED"]


class Command(BaseModel):
    model_config = ConfigDict(extra="forbid")
    reason_code: Reason


class AccountStatus(Command):
    expected_status: Literal["ACTIVE", "LOCKED"]
    status: Literal["ACTIVE", "LOCKED"]


class AccountRole(Command):
    expected_status: Literal["ACTIVE", "LOCKED"]
    expected_roles: list[Literal["learner", "expert", "admin"]] = Field(max_length=3)
    role: Literal["learner", "expert", "admin"]
    grant: StrictBool


class ReportDecision(Command):
    expected_status: Literal["OPEN", "IN_REVIEW"]
    status: Literal["IN_REVIEW", "RESOLVED", "REJECTED"]
    resolution: str = Field(min_length=1, max_length=2000)


class SourceRetirement(Command):
    expected_status: Literal["ACTIVE"]
    expected_checksum: str = Field(pattern=r"^[a-f0-9]{64}$")


class ConsoleRepository:
    def __init__(self, operations, content):
        self.operations, self.content = operations, content

    def database(self, section):
        db = self.content if section in ("sources", "reports") else self.operations
        if db is None:
            raise unavailable()
        return db

    @staticmethod
    def execute(database, user, sql, params, *, read_only=False):
        try:
            with database.transaction(user, read_only=read_only) as c:
                return c.execute(sql, params).fetchone()["value"]
        except DatabaseUnavailable as error:
            state = getattr(error.__cause__, "sqlstate", None)
            status, code = {
                "42501": (403, "console_forbidden"),
                "P9409": (409, "console_conflict"),
                "P9404": (404, "console_not_found"),
                "23514": (409, "console_invariant"),
                "22023": (422, "console_invalid"),
            }.get(state, (503, "database_unavailable"))
            raise HTTPException(
                status,
                detail={"code": code, "message": "Không thể hoàn tất yêu cầu."},
                headers={"Cache-Control": "no-store"},
            ) from None

    def read(self, user, section, after=None, limit=30, status=None, search=None):
        return self.execute(
            self.database(section),
            user,
            "select app_private.console_read(%s,%s,%s,%s,%s) as value",
            (section, after, limit, status, search),
            read_only=True,
        )

    def command(self, user, section, action, target, body, key):
        return self.execute(
            self.database(section),
            user,
            "select app_private.console_command(%s,%s,%s,%s) as value",
            (action, target, Jsonb(body.model_dump(mode="json")), key),
        )


router = APIRouter(
    prefix="/admin/console", tags=["functional admin"], dependencies=[Depends(no_store)]
)


def repository(request: Request) -> ConsoleRepository:
    return request.app.state.console_repository


Repo = Annotated[ConsoleRepository, Depends(repository)]
Key = Annotated[UUID, Header(alias="Idempotency-Key")]


@router.get("/{section}")
def listing(
    section: Section,
    user: CurrentUser,
    repo: Repo,
    after: UUID | None = None,
    limit: Annotated[int, Query(ge=1, le=100)] = 30,
    status: Annotated[str | None, Query(max_length=40)] = None,
    search: Annotated[str | None, Query(max_length=160)] = None,
):
    return repo.read(user.user_id, section, after, limit, status, search)


@router.post("/accounts/{target}/status")
def account_status(target: UUID, body: AccountStatus, user: CurrentUser, repo: Repo, key: Key):
    return repo.command(user.user_id, "accounts", "account_status", target, body, key)


@router.post("/accounts/{target}/role")
def account_role(target: UUID, body: AccountRole, user: CurrentUser, repo: Repo, key: Key):
    return repo.command(user.user_id, "accounts", "account_role", target, body, key)


@router.post("/reports/{target}/resolve")
def report_resolve(target: UUID, body: ReportDecision, user: CurrentUser, repo: Repo, key: Key):
    return repo.command(user.user_id, "reports", "report_resolve", target, body, key)


@router.post("/sources/{target}/retire")
def source_retire(target: UUID, body: SourceRetirement, user: CurrentUser, repo: Repo, key: Key):
    return repo.command(user.user_id, "sources", "source_retire", target, body, key)
