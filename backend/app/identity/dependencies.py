from typing import Annotated

from fastapi import Depends, HTTPException, Request, Response
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.identity.principal import Principal
from app.identity.repository import AccountRepository
from app.identity.token_verifier import AuthUnavailable, InvalidAccessToken, SupabaseTokenVerifier

bearer = HTTPBearer(auto_error=False, scheme_name="SupabaseAccessToken")
Credentials = Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)]


def get_token_verifier(request: Request) -> SupabaseTokenVerifier:
    verifier = request.app.state.token_verifier
    if verifier is None:
        raise _unavailable()
    return verifier


def _unavailable() -> HTTPException:
    return HTTPException(
        status_code=503,
        detail={
            "code": "auth_unavailable",
            "message": "Authentication is temporarily unavailable.",
        },
        headers={"Cache-Control": "no-store", "Retry-After": "5"},
    )


def get_current_user(
    credentials: Credentials,
    response: Response,
    request: Request,
) -> Principal:
    # Resolve missing credentials before configuration or any external network access.
    invalid = HTTPException(
        status_code=401,
        detail={
            "code": "invalid_access_token",
            "message": "A valid user access token is required.",
        },
        headers={"WWW-Authenticate": "Bearer", "Cache-Control": "no-store"},
    )
    if credentials is None:
        raise invalid
    verifier = get_token_verifier(request)
    try:
        principal = verifier.verify(credentials.credentials)
    except InvalidAccessToken:
        raise invalid from None
    except AuthUnavailable:
        raise _unavailable() from None
    response.headers["Cache-Control"] = "no-store"
    return principal


CurrentUser = Annotated[Principal, Depends(get_current_user)]


def get_account_repository(request: Request) -> AccountRepository:
    repository = request.app.state.account_repository
    if repository is None:
        raise HTTPException(
            status_code=503,
            detail={
                "code": "database_unavailable",
                "message": "Account data is temporarily unavailable.",
            },
            headers={"Cache-Control": "no-store", "Retry-After": "5"},
        )
    return repository


Accounts = Annotated[AccountRepository, Depends(get_account_repository)]
