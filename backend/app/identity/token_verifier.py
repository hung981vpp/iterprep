from json import JSONDecodeError
from uuid import UUID

import jwt
from jwt import PyJWKClient
from jwt.exceptions import (
    InvalidTokenError,
    PyJWKClientConnectionError,
    PyJWKClientError,
    PyJWKError,
    PyJWKSetError,
)

from app.identity.principal import Principal


class InvalidAccessToken(Exception):
    pass


class AuthUnavailable(Exception):
    pass


class SupabaseTokenVerifier:
    """Validate Supabase user access tokens with the configured project's public JWKS."""

    algorithms = ("ES256", "RS256")

    def __init__(self, project_url: str):
        self.issuer = f"{project_url}/auth/v1"
        # TTL bounds trust in revoked keys; avoid an indefinitely cached individual key.
        # PyJWT also rate-limits refreshes for unknown kids to one per 30 seconds.
        self.jwks = PyJWKClient(
            f"{self.issuer}/.well-known/jwks.json",
            cache_keys=False,
            lifespan=300,
            timeout=5,
            cooldown_duration=30,
        )

    def verify(self, token: str) -> Principal:
        if len(token) > 8192:
            raise InvalidAccessToken
        try:
            header = jwt.get_unverified_header(token)
            kid = header.get("kid")
            if header.get("alg") not in self.algorithms or not isinstance(kid, str) or not kid:
                raise InvalidAccessToken
            if len(kid) > 256:
                raise InvalidAccessToken
            # No URL or key from the token header is used for discovery.
            key = self.jwks.get_signing_key(kid)
            if key.algorithm_name != header["alg"]:
                raise InvalidAccessToken
            claims = jwt.decode(
                token,
                key.key,
                algorithms=list(self.algorithms),
                issuer=self.issuer,
                audience="authenticated",
                options={"require": ["exp", "iat", "sub", "iss", "aud", "session_id"]},
            )
            if claims.get("role") != "authenticated" or claims.get("is_anonymous") is not False:
                raise InvalidAccessToken
            user_id = UUID(claims["sub"])
            session_id = UUID(claims["session_id"])
        except (PyJWKClientConnectionError, PyJWKSetError, PyJWKError, JSONDecodeError) as error:
            raise AuthUnavailable from error
        except (
            InvalidTokenError,
            PyJWKClientError,
            ValueError,
            TypeError,
            AttributeError,
            OverflowError,
        ) as error:
            raise InvalidAccessToken from error

        metadata = claims.get("user_metadata")
        if not isinstance(metadata, dict):
            metadata = {}
        return Principal(
            user_id=user_id,
            session_id=session_id,
            email=_display_text(claims.get("email")),
            display_name=_display_text(metadata.get("full_name"))
            or _display_text(metadata.get("name")),
            avatar_url=_display_text(metadata.get("avatar_url"))
            or _display_text(metadata.get("picture")),
        )


def _display_text(value: object) -> str | None:
    return value if isinstance(value, str) and value.strip() else None
