import io
import json
from time import time
from types import SimpleNamespace
from urllib.error import URLError
from uuid import UUID, uuid4

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import ec, rsa
from fastapi.testclient import TestClient

from app.core.database import DatabaseUnavailable
from app.core.settings import Settings
from app.identity.dependencies import get_account_repository
from app.identity.repository import AccountRecord
from app.main import create_app

PROJECT = "https://project.supabase.co"
ISSUER = f"{PROJECT}/auth/v1"
USER_ID = str(uuid4())
SESSION_ID = str(uuid4())


def public_jwk(key, kid="primary", algorithm="ES256"):
    implementation = jwt.algorithms.get_default_algorithms()[algorithm]
    value = json.loads(implementation.to_jwk(key.public_key()))
    return value | {"kid": kid, "alg": algorithm, "use": "sig"}


@pytest.fixture
def auth(monkeypatch):
    key = ec.generate_private_key(ec.SECP256R1())
    state = SimpleNamespace(keys=[public_jwk(key)], calls=0, error=None, clock=1000.0)

    def open_jwks(request, timeout):
        assert request.full_url == f"{ISSUER}/.well-known/jwks.json"
        assert timeout == 5
        state.calls += 1
        if state.error:
            raise state.error
        return io.BytesIO(json.dumps({"keys": state.keys}).encode())

    monkeypatch.setattr(
        "jwt.jwks_client.urllib.request.build_opener",
        lambda *handlers: SimpleNamespace(open=open_jwks),
    )
    clock = SimpleNamespace(monotonic=lambda: state.clock)
    monkeypatch.setattr("jwt.jwks_client.time", clock)
    monkeypatch.setattr("jwt.jwk_set_cache.time", clock)
    monkeypatch.setattr("jwt.api_jwk.time", clock)

    def token(changes=None, *, signing_key=None, kid="primary", algorithm="ES256", remove=()):
        now = int(time())
        claims = {
            "iss": ISSUER,
            "aud": "authenticated",
            "sub": USER_ID,
            "session_id": SESSION_ID,
            "iat": now - 1,
            "exp": now + 3600,
            "role": "authenticated",
            "is_anonymous": False,
            "email": "learner@example.test",
            "user_metadata": {"full_name": "Người học", "avatar_url": "https://example.test/a.png"},
        } | (changes or {})
        for name in remove:
            claims.pop(name, None)
        return jwt.encode(claims, signing_key or key, algorithm=algorithm, headers={"kid": kid})

    account = SimpleNamespace(
        status="ACTIVE", roles=("learner",), missing=False, error=False, name="Tên trong database"
    )

    def get_account(user_id):
        if account.error:
            raise DatabaseUnavailable("Secret diagnostic details")
        if account.missing:
            return None
        return AccountRecord(user_id, account.name, account.status, account.roles)

    def update_name(user_id, name):
        result = get_account(user_id)
        if result and result.account_status == "ACTIVE":
            account.name = name
        return get_account(user_id)

    app = create_app(Settings(_env_file=None, supabase_url=PROJECT, database_url=""))
    app.dependency_overrides[get_account_repository] = lambda: SimpleNamespace(
        get=get_account, update_name=update_name
    )
    with TestClient(app) as client:
        yield SimpleNamespace(client=client, token=token, state=state, account=account, app=app)


def get_me(auth, token):
    return auth.client.get("/v1/me", headers={"Authorization": f"Bearer {token}"})


def test_every_content_operation_requires_verified_bearer(auth):
    document = auth.client.get("/openapi.json").json()
    routes = [
        (method, path)
        for path, methods in document["paths"].items()
        if path.startswith("/v1/admin/content")
        for method in methods
    ]
    assert len(routes) == 16
    for method, path in routes:
        path = (
            path.replace("{framework_id}", str(uuid4()))
            .replace("{skill_id}", str(uuid4()))
            .replace("{code}", "python")
        )
        response = auth.client.request(method, path, json={})
        assert response.status_code == 401, (method, path, response.status_code)
        assert response.headers["cache-control"] == "no-store"


def test_patch_name_uses_verified_owner_and_trims_input(auth):
    response = auth.client.patch(
        "/v1/me",
        json={"display_name": "  Tên mới  "},
        headers={"Authorization": f"Bearer {auth.token()}"},
    )
    assert response.status_code == 200
    assert response.json()["display_name"] == "Tên mới"
    assert response.json()["id"] == USER_ID
    assert get_me(auth, auth.token()).json()["display_name"] == "Tên mới"


def test_mobile_login_uses_verified_identity_and_rejects_client_timestamps(auth):
    from datetime import UTC, datetime

    calls = []
    timestamp = datetime(2026, 12, 24, 6, 0, tzinfo=UTC)

    def record(user, session):
        calls.append((user, session))
        return timestamp

    auth.app.dependency_overrides[get_account_repository] = lambda: SimpleNamespace(
        record_mobile_login=record
    )
    headers = {"Authorization": f"Bearer {auth.token()}"}
    assert auth.client.post("/v1/me/mobile-login", json={}).status_code == 401
    assert not calls
    response = auth.client.post("/v1/me/mobile-login", headers=headers, json={})
    assert response.status_code == 200
    assert response.json() == {"last_mobile_login_at": "2026-12-24T06:00:00Z"}
    assert calls == [(UUID(USER_ID), UUID(SESSION_ID))]
    for field in ("user_id", "session_id", "recorded_at", "last_mobile_login_at"):
        assert (
            auth.client.post(
                "/v1/me/mobile-login", headers=headers, json={field: "SYNTHETIC"}
            ).status_code
            == 422
        )
    assert len(calls) == 1


def test_mobile_login_failures_do_not_return_a_success_timestamp(auth):
    from app.core.database import DatabaseUnavailable

    def unavailable(*_):
        raise DatabaseUnavailable("SYNTHETIC_PRIVATE_DIAGNOSTIC")

    for callback, expected in ((lambda *_: None, 403), (unavailable, 503)):
        auth.app.dependency_overrides[get_account_repository] = lambda: SimpleNamespace(
            record_mobile_login=callback
        )
        response = auth.client.post(
            "/v1/me/mobile-login",
            json={},
            headers={"Authorization": f"Bearer {auth.token()}"},
        )
        assert response.status_code == expected
        assert "last_mobile_login_at" not in response.json()
        assert "SYNTHETIC_PRIVATE_DIAGNOSTIC" not in response.text


@pytest.mark.parametrize(
    "payload",
    [
        {},
        {"display_name": " "},
        {"display_name": "x" * 121},
        {"display_name": "a\nb"},
        {"display_name": "a\x7fb"},
        {"display_name": "Valid", "roles": ["admin"]},
        {"display_name": "Valid", "id": str(uuid4())},
    ],
)
def test_patch_rejects_invalid_name_and_mass_assignment(auth, payload):
    assert (
        auth.client.patch(
            "/v1/me", json=payload, headers={"Authorization": f"Bearer {auth.token()}"}
        ).status_code
        == 422
    )
    assert auth.account.name == "Tên trong database"


def test_patch_locked_account_does_not_change_name(auth):
    auth.account.status = "LOCKED"
    response = auth.client.patch(
        "/v1/me",
        json={"display_name": "Blocked"},
        headers={"Authorization": f"Bearer {auth.token()}"},
    )
    assert response.status_code == 403
    assert response.json()["detail"]["code"] == "account_locked"
    assert auth.account.name == "Tên trong database"


@pytest.mark.parametrize(
    "method,path",
    [
        ("GET", "/v1/catalog/roles"),
        ("GET", "/v1/catalog/technologies"),
        ("GET", "/v1/catalog/frameworks"),
        ("GET", f"/v1/catalog/frameworks/{uuid4()}"),
        ("GET", "/v1/goals"),
        ("POST", "/v1/goals"),
        ("PATCH", "/v1/me"),
    ],
)
def test_new_endpoints_require_verified_auth(auth, method, path):
    response = auth.client.request(method, path)
    assert response.status_code == 401
    assert response.headers["cache-control"] == "no-store"


def test_career_http_contract_and_validation(auth):
    from app.content.schemas import FrameworkPage, GoalPage

    calls = []

    def frameworks(*args):
        calls.append(args)
        return FrameworkPage(items=[])

    auth.app.state.career_repository = SimpleNamespace(
        frameworks=frameworks,
        goals=lambda *args: GoalPage(items=[]),
        roles=lambda *args: [],
    )
    headers = {"Authorization": f"Bearer {auth.token()}"}
    response = auth.client.get("/v1/catalog/frameworks?limit=1&level=JUNIOR", headers=headers)
    assert response.status_code == 200 and response.json() == {"items": [], "next_cursor": None}
    assert str(calls[0][0]) == USER_ID and calls[0][1:] == (1, None, None, "JUNIOR", None)
    assert response.headers["cache-control"] == "no-store"
    for query in ("limit=0", "limit=101", "cursor=wrong", "level=ADMIN"):
        assert (
            auth.client.get("/v1/catalog/frameworks?" + query, headers=headers).status_code == 422
        )
    assert (
        auth.client.post(
            "/v1/goals", json={"framework_id": str(uuid4())}, headers=headers
        ).status_code
        == 422
    )
    assert (
        auth.client.post(
            "/v1/goals",
            json={"framework_id": str(uuid4()), "user_id": str(uuid4())},
            headers=headers | {"Idempotency-Key": str(uuid4())},
        ).status_code
        == 422
    )


def test_career_repository_errors_are_sanitized(auth):
    from app.content.repository import CareerError

    state = SimpleNamespace(error=CareerError("forbidden", 403))

    def goals(*args):
        raise state.error

    auth.app.state.career_repository = SimpleNamespace(goals=goals)
    headers = {"Authorization": f"Bearer {auth.token()}"}
    assert auth.client.get("/v1/goals", headers=headers).status_code == 403
    state.error = DatabaseUnavailable("Secret DSN")
    response = auth.client.get("/v1/goals", headers=headers)
    assert response.status_code == 503 and "Secret" not in response.text
    assert response.headers["retry-after"] == "5"


def test_verified_identity_loads_name_and_roles_from_database(auth):
    response = get_me(auth, auth.token({"user_metadata": {"name": "Người học", "role": "admin"}}))
    assert response.status_code == 200
    assert response.headers["cache-control"] == "no-store"
    assert response.json() == {
        "id": USER_ID,
        "email": "learner@example.test",
        "display_name": "Tên trong database",
        "avatar_url": None,
        "account_status": "ACTIVE",
        "roles": ["learner"],
    }
    assert get_me(auth, auth.token()).status_code == 200
    assert auth.state.calls == 1


@pytest.mark.parametrize("header", [None, "", "Basic abc", "Bearer", "Bearer not-a-jwt"])
def test_missing_or_malformed_bearer_is_401_without_network(auth, header):
    headers = {"Authorization": header} if header is not None else {}
    response = auth.client.get("/v1/me", headers=headers)
    assert response.status_code == 401
    assert response.headers["www-authenticate"] == "Bearer"
    assert response.headers["cache-control"] == "no-store"
    assert auth.state.calls == 0


@pytest.mark.parametrize(
    "changes",
    [
        {"exp": 1},
        {"iat": int(time()) + 3600},
        {"nbf": int(time()) + 3600},
        {"iss": "https://other.supabase.co/auth/v1"},
        {"aud": "service_role"},
        {"sub": "not-a-uuid"},
        {"session_id": "not-a-session"},
        {"session_id": None},
        {"role": "service_role"},
        {"role": "anon"},
        {"is_anonymous": True},
        {"is_anonymous": "false"},
    ],
)
def test_unacceptable_signed_claims_are_rejected(auth, changes):
    response = get_me(auth, auth.token(changes))
    assert response.status_code == 401
    assert response.json()["detail"]["code"] == "invalid_access_token"


@pytest.mark.parametrize("claim", ["sub", "session_id", "iss", "aud", "exp", "iat", "is_anonymous"])
def test_required_claims_cannot_be_omitted(auth, claim):
    assert get_me(auth, auth.token(remove=[claim])).status_code == 401


def test_wrong_signature_is_rejected(auth):
    forged = auth.token(signing_key=ec.generate_private_key(ec.SECP256R1()))
    response = get_me(auth, forged)
    assert response.status_code == 401
    assert forged not in response.text


def test_token_algorithm_must_match_the_trusted_signing_key(auth):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    # An RSA token reuses the identifier of an EC signing key in the trusted JWKS.
    assert get_me(auth, auth.token(signing_key=key, algorithm="RS256")).status_code == 401


@pytest.mark.parametrize("algorithm,key", [("none", ""), ("HS256", "x" * 32)])
def test_unsigned_and_symmetric_tokens_are_rejected_without_discovery(auth, algorithm, key):
    forged = jwt.encode({"sub": USER_ID}, key, algorithm=algorithm, headers={"kid": "primary"})
    assert get_me(auth, forged).status_code == 401
    assert auth.state.calls == 0


def test_oversized_token_is_rejected_without_discovery(auth):
    assert get_me(auth, "x" * 8193).status_code == 401
    assert auth.state.calls == 0


def test_jwks_outage_is_503_without_exposing_internal_error(auth):
    auth.state.error = URLError("internal address and diagnostic details")
    response = get_me(auth, auth.token())
    assert response.status_code == 503
    assert response.headers["retry-after"] == "5"
    assert "internal address" not in response.text
    assert auth.client.get("/health").status_code == 200
    auth.state.error = None
    assert get_me(auth, auth.token()).status_code == 200


def test_key_rotation_unknown_key_cooldown_and_revocation(auth):
    assert get_me(auth, auth.token()).status_code == 200
    rotated_key = ec.generate_private_key(ec.SECP256R1())
    rotated = auth.token(signing_key=rotated_key, kid="rotated")
    for _ in range(3):
        assert get_me(auth, rotated).status_code == 401
    assert auth.state.calls == 1  # Unknown kids do not trigger a network flood.
    auth.state.keys = [public_jwk(rotated_key, "rotated")]
    auth.state.clock += 31
    assert get_me(auth, rotated).status_code == 200
    assert auth.state.calls == 2
    assert get_me(auth, auth.token()).status_code == 401  # Removed key is no longer trusted.
    auth.state.clock += 301
    assert get_me(auth, rotated).status_code == 200
    assert auth.state.calls == 3  # Set cache has a finite TTL.


def test_rsa_signing_keys_are_supported(auth):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    auth.state.keys = [public_jwk(key, algorithm="RS256")]
    assert get_me(auth, auth.token(signing_key=key, algorithm="RS256")).status_code == 200


def test_missing_configuration_fails_closed_while_health_still_works():
    with TestClient(create_app(Settings(_env_file=None, supabase_url=""))) as client:
        assert client.get("/health").status_code == 200
        assert client.get("/v1/me").status_code == 401
        response = client.get("/v1/me", headers={"Authorization": "Bearer some-token"})
        assert response.status_code == 503


def test_openapi_documents_bearer_auth(auth):
    operation = auth.client.get("/openapi.json").json()["paths"]["/v1/me"]["get"]
    assert operation["security"] == [{"SupabaseAccessToken": []}]


def test_same_valid_token_is_rejected_immediately_after_account_lock(auth):
    token = auth.token()
    assert get_me(auth, token).status_code == 200
    auth.account.status = "LOCKED"
    response = get_me(auth, token)
    assert response.status_code == 403
    assert response.json()["detail"]["code"] == "account_locked"
    assert response.headers["cache-control"] == "no-store"


def test_role_revocation_is_visible_without_refreshing_the_jwt(auth):
    token = auth.token({"user_metadata": {"role": "admin"}})
    auth.account.roles = ("expert", "learner")
    assert get_me(auth, token).json()["roles"] == ["expert", "learner"]
    auth.account.roles = ("learner",)
    assert get_me(auth, token).json()["roles"] == ["learner"]


def test_missing_profile_does_not_fall_back_to_jwt_display_metadata(auth):
    auth.account.missing = True
    response = get_me(auth, auth.token())
    assert response.status_code == 403
    assert response.json()["detail"]["code"] == "account_unavailable"


def test_database_outage_is_503_and_does_not_expose_connection_details(auth):
    auth.account.error = True
    response = get_me(auth, auth.token())
    assert response.status_code == 503
    assert response.headers["retry-after"] == "5"
    assert "Secret diagnostic" not in response.text


def test_missing_database_config_fails_closed(auth):
    auth.app.dependency_overrides.pop(get_account_repository)
    response = get_me(auth, auth.token())
    assert response.status_code == 503
    assert response.json()["detail"]["code"] == "database_unavailable"


def test_google_picture_is_display_metadata_only(auth):
    picture = "https://lh3.googleusercontent.com/a/SYNTHETIC=s96-c"
    response = get_me(auth, auth.token({"user_metadata": {"picture": picture, "role": "admin"}}))
    assert response.status_code == 200
    assert response.json()["avatar_url"] == picture
    assert response.json()["roles"] == ["learner"]
