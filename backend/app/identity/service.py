from app.identity.principal import Principal
from app.identity.repository import AccountRepository
from app.identity.schemas import AccountResponse


class AccountLocked(Exception):
    pass


class AccountUnavailable(Exception):
    pass


def my_account(
    principal: Principal, repository: AccountRepository, *, display_name: str | None = None
) -> AccountResponse:
    record = (
        repository.get(principal.user_id)
        if display_name is None
        else repository.update_name(principal.user_id, display_name)
    )
    if record is None:
        raise AccountUnavailable
    if record.account_status == "LOCKED":
        raise AccountLocked
    return AccountResponse(
        id=record.id,
        email=principal.email,
        display_name=record.display_name,
        avatar_url=principal.avatar_url,
        account_status=record.account_status,
        roles=list(record.roles),
    )
