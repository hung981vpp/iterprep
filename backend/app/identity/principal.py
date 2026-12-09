from dataclasses import dataclass
from uuid import UUID


@dataclass(frozen=True)
class Principal:
    """Verified session identity; display metadata never grants application permissions."""

    user_id: UUID
    session_id: UUID
    email: str | None
    display_name: str | None
    avatar_url: str | None
