from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.identity.repository import ApplicationRole


class AccountResponse(BaseModel):
    id: UUID
    email: str | None
    display_name: str | None
    avatar_url: str | None
    account_status: Literal["ACTIVE", "LOCKED"]
    roles: list[ApplicationRole]


class MobileLoginRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")


class MobileLoginResponse(BaseModel):
    last_mobile_login_at: datetime


class AccountUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    display_name: str = Field(min_length=1, max_length=120)

    @field_validator("display_name")
    @classmethod
    def single_line_name(cls, value: str) -> str:
        if any(ord(c) < 32 or ord(c) == 127 for c in value):
            raise ValueError("Display name must be a single line")
        return value
