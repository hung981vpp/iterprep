from fastapi import APIRouter, HTTPException

from app.core.database import DatabaseUnavailable
from app.identity.dependencies import Accounts, CurrentUser
from app.identity.schemas import (
    AccountResponse,
    AccountUpdate,
    MobileLoginRequest,
    MobileLoginResponse,
)
from app.identity.service import AccountLocked, AccountUnavailable, my_account

router = APIRouter(tags=["identity"])


@router.get(
    "/me",
    responses={
        401: {"description": "Invalid user session"},
        403: {"description": "Account locked or unavailable"},
        503: {"description": "Auth unavailable"},
    },
)
def me(current_user: CurrentUser, accounts: Accounts) -> AccountResponse:
    return _account(current_user, accounts)


@router.post("/me/mobile-login")
def mobile_login(
    payload: MobileLoginRequest, current_user: CurrentUser, accounts: Accounts
) -> MobileLoginResponse:
    try:
        timestamp = accounts.record_mobile_login(current_user.user_id, current_user.session_id)
    except DatabaseUnavailable:
        raise HTTPException(
            status_code=503,
            detail={"code": "database_unavailable", "message": "Account data is unavailable."},
            headers={"Cache-Control": "no-store", "Retry-After": "5"},
        ) from None
    if timestamp is None:
        raise HTTPException(
            status_code=403,
            detail={"code": "account_unavailable", "message": "Account access is unavailable."},
            headers={"Cache-Control": "no-store"},
        )
    return MobileLoginResponse(last_mobile_login_at=timestamp)


@router.patch(
    "/me",
    responses={
        403: {"description": "Account locked or unavailable"},
        503: {"description": "Database unavailable"},
    },
)
def update_me(
    payload: AccountUpdate, current_user: CurrentUser, accounts: Accounts
) -> AccountResponse:
    return _account(current_user, accounts, display_name=payload.display_name)


def _account(current_user, accounts, **kwargs) -> AccountResponse:
    try:
        return my_account(current_user, accounts, **kwargs)
    except (AccountLocked, AccountUnavailable) as error:
        code = "account_locked" if isinstance(error, AccountLocked) else "account_unavailable"
        raise HTTPException(
            status_code=403,
            detail={"code": code, "message": "Account access is unavailable."},
            headers={"Cache-Control": "no-store"},
        ) from None
    except DatabaseUnavailable:
        raise HTTPException(
            status_code=503,
            detail={
                "code": "database_unavailable",
                "message": "Account data is temporarily unavailable.",
            },
            headers={"Cache-Control": "no-store", "Retry-After": "5"},
        ) from None
