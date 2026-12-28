"""Secret-safe, bounded Admin control plane. GET never writes or calls a provider."""

import logging
from typing import Annotated, Literal
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request, Response
from fastapi.exceptions import RequestValidationError, ResponseValidationError
from fastapi.responses import JSONResponse
from fastapi.routing import APIRoute

from app.identity.dependencies import CurrentUser

from .contracts import (
    ConfigDraft,
    ConnectionSetupRequest,
    ImpactMutation,
    ModelCatalogRequest,
    ProviderDraft,
    Reason,
    TestRequest,
    VerificationRequest,
)
from .crypto import ControlError
from .responses import ConnectionCheck, ConnectionSetup, ModelCatalog, Mutation, Read
from .service import ConfigurationService


def failure(code, status):
    correlation_id = str(uuid4())
    # Ingress owns denied-request telemetry. Domain audit is transaction-bound and
    # requires current admin authority; never broaden DB grants for rejected actors.
    reason = (
        "AUTHORIZATION_DENIED"
        if status in (401, 403)
        else "DESTINATION_DENIED"
        if code == "provider_destination_not_allowed"
        else None
    )
    if reason:
        logging.getLogger("iterprep.ai_configuration.security").warning(
            "ai_configuration_denied reason_code=%s correlation_id=%s", reason, correlation_id
        )
    return JSONResponse(
        status_code=status,
        content={"detail": {"code": code, "correlation_id": correlation_id}},
        headers={"Cache-Control": "no-store"},
    )


class SensitiveRoute(APIRoute):
    def get_route_handler(self):
        original = super().get_route_handler()

        async def handler(request):
            # Bound actual received bytes, including chunked bodies. Never log body/headers.
            if request.method == "POST":
                size = 0
                pieces = []
                async for part in request.stream():
                    size += len(part)
                    if size > 65536:
                        return failure("request_too_large", 413)
                    pieces.append(part)
                request._body = b"".join(pieces)
            try:
                return await original(request)
            except ResponseValidationError:
                return failure("invalid_internal_configuration_response", 500)
            except RequestValidationError as e:
                # Report only an allowlisted field code, never values or error bodies.
                code = (
                    "invalid_provider_model"
                    if any(error["loc"] == ("body", "model") for error in e.errors())
                    else "invalid_configuration_request"
                )
                return failure(code, 422)
            except ControlError as e:
                return failure(e.code, e.status)
            except HTTPException as e:
                # Preserve authentication status but never untrusted detail.
                return failure(
                    "invalid_access_token" if e.status_code == 401 else "authorization_unavailable",
                    e.status_code,
                )

        return handler


def no_store(response: Response):
    response.headers["Cache-Control"] = "no-store"


router = APIRouter(
    prefix="/admin/ai",
    tags=["AI provider configuration"],
    route_class=SensitiveRoute,
    dependencies=[Depends(no_store)],
)


def service(request: Request) -> ConfigurationService:
    return request.app.state.provider_configuration_service


Service = Annotated[ConfigurationService, Depends(service)]
Key = Annotated[UUID, Header(alias="Idempotency-Key")]
Match = Annotated[str, Header(alias="If-Match")]


@router.post("/models/discover", response_model=ModelCatalog)
def discover_models(body: ModelCatalogRequest, user: CurrentUser, s: Service):
    return s.models(user.user_id, body)


@router.post(
    "/provider-versions/{identity}/check-connection",
    response_model=ConnectionCheck,
)
def check_connection(identity: UUID, body: ConnectionSetupRequest, user: CurrentUser, s: Service):
    return s.check_connection(user.user_id, identity)


@router.post(
    "/provider-versions/{identity}/check-and-enable",
    status_code=202,
    response_model=ConnectionSetup,
)
def check_and_enable(
    identity: UUID, body: ConnectionSetupRequest, user: CurrentUser, s: Service, key: Key
):
    return s.connection_setup(user.user_id, user.session_id, "START", identity=identity, key=key)


@router.get("/connection-setups/{identity}", response_model=ConnectionSetup)
def connection_setup(identity: UUID, user: CurrentUser, s: Service):
    return s.connection_setup(user.user_id, user.session_id, "READ", identity=identity)


@router.get("/readiness", response_model=Read, response_model_exclude_unset=True)
@router.get("/policies/current", response_model=Read, response_model_exclude_unset=True)
def readiness(user: CurrentUser, s: Service, request: Request):
    return s.read(
        user.user_id, "policies" if request.url.path.endswith("/policies/current") else "readiness"
    )


@router.get("/operation-configs/current", response_model=Read, response_model_exclude_unset=True)
def current(user: CurrentUser, s: Service, response: Response):
    result = s.read(user.user_id, "current")
    response.headers["ETag"] = result["etag"]
    return result


@router.get("/providers", response_model=Read, response_model_exclude_unset=True)
def providers(
    user: CurrentUser,
    s: Service,
    limit: Annotated[int, Query(ge=1, le=100)] = 25,
    cursor: Annotated[str | None, Query(max_length=4096)] = None,
    purpose: Literal["GENERATION", "EMBEDDING"] | None = None,
    state: Literal["DRAFT", "VERIFIED", "RETIRED", "REVOKED"] | None = None,
):
    return s.read(
        user.user_id,
        "providers",
        limit=limit,
        cursor=cursor,
        filters={k: v for k, v in {"purpose": purpose, "state": state}.items() if v},
    )


@router.get("/operation-configs", response_model=Read, response_model_exclude_unset=True)
def configurations(
    user: CurrentUser,
    s: Service,
    limit: Annotated[int, Query(ge=1, le=100)] = 25,
    cursor: Annotated[str | None, Query(max_length=4096)] = None,
    status: Literal["DRAFT", "ACTIVE", "RETIRED"] | None = None,
):
    return s.read(
        user.user_id,
        "configs",
        limit=limit,
        cursor=cursor,
        filters={"status": status} if status else {},
    )


@router.get("/provider-versions/{identity}", response_model=Read, response_model_exclude_unset=True)
def provider(identity: UUID, user: CurrentUser, s: Service):
    return s.read(user.user_id, "provider", identity)


@router.get("/operation-configs/{identity}", response_model=Read, response_model_exclude_unset=True)
def configuration(identity: UUID, user: CurrentUser, s: Service):
    return s.read(user.user_id, "config", identity)


@router.get("/jobs/{identity}", response_model=Read, response_model_exclude_unset=True)
def job(identity: UUID, user: CurrentUser, s: Service):
    return s.read(user.user_id, "job", identity)


@router.get(
    "/provider-versions/{identity}/test-readiness",
    response_model=Read,
    response_model_exclude_unset=True,
)
@router.get(
    "/operation-configs/{identity}/ai-readiness",
    response_model=Read,
    response_model_exclude_unset=True,
)
def target_readiness(identity: UUID, user: CurrentUser, s: Service, request: Request):
    return s.read(
        user.user_id,
        "provider_readiness" if "/provider-versions/" in request.url.path else "config_readiness",
        identity,
    )


@router.get(
    "/provider-versions/{identity}/impact", response_model=Read, response_model_exclude_unset=True
)
@router.get(
    "/credentials/{identity}/impact", response_model=Read, response_model_exclude_unset=True
)
@router.get(
    "/operation-configs/{identity}/impact", response_model=Read, response_model_exclude_unset=True
)
def impact(
    identity: UUID,
    action: Literal["RETIRE", "REVOKE", "ACTIVATE", "ROLLBACK"],
    user: CurrentUser,
    s: Service,
    request: Request,
    response: Response,
):
    expected = (
        "RETIRE"
        if "/provider-versions/" in request.url.path
        else ("REVOKE" if "/credentials/" in request.url.path else None)
    )
    if (expected and action != expected) or (
        not expected and action not in ("ACTIVATE", "ROLLBACK")
    ):
        raise ControlError("invalid_impact_action", 422)
    result = s.impact(user.user_id, action, identity)
    response.headers["ETag"] = result["etag"]
    return result


@router.post(
    "/provider-versions",
    status_code=201,
    response_model=Mutation,
    response_model_exclude_unset=True,
)
def create(body: ProviderDraft, user: CurrentUser, s: Service, key: Key):
    return s.mutate(user.user_id, "CREATE_PROVIDER", key, body)


@router.post(
    "/provider-versions/{identity}/tests",
    status_code=202,
    response_model=Mutation,
    response_model_exclude_unset=True,
)
def probe(identity: UUID, body: TestRequest, user: CurrentUser, s: Service, key: Key):
    return s.mutate(user.user_id, "QUEUE_TEST", key, body, identity=identity)


@router.post("/jobs/{identity}/cancel", response_model=Mutation, response_model_exclude_unset=True)
def cancel(identity: UUID, body: Reason, user: CurrentUser, s: Service, key: Key):
    return s.mutate(user.user_id, "CANCEL_TEST", key, body, identity=identity)


@router.post(
    "/provider-versions/{identity}/retire",
    response_model=Mutation,
    response_model_exclude_unset=True,
)
def retire(
    identity: UUID, body: ImpactMutation, user: CurrentUser, s: Service, key: Key, if_match: Match
):
    return s.mutate(
        user.user_id, "RETIRE_PROVIDER", key, body, identity=identity, if_match=if_match
    )


@router.post(
    "/credentials/{identity}/revoke", response_model=Mutation, response_model_exclude_unset=True
)
def revoke(
    identity: UUID, body: ImpactMutation, user: CurrentUser, s: Service, key: Key, if_match: Match
):
    return s.mutate(
        user.user_id, "REVOKE_CREDENTIAL", key, body, identity=identity, if_match=if_match
    )


@router.post(
    "/operation-configs",
    status_code=201,
    response_model=Mutation,
    response_model_exclude_unset=True,
)
def config_draft(body: ConfigDraft, user: CurrentUser, s: Service, key: Key):
    return s.mutate(user.user_id, "CREATE_CONFIG", key, body)


@router.post(
    "/operation-configs/{identity}/activate",
    response_model=Mutation,
    response_model_exclude_unset=True,
)
def activate(
    identity: UUID, body: ImpactMutation, user: CurrentUser, s: Service, key: Key, if_match: Match
):
    return s.mutate(
        user.user_id, "ACTIVATE_CONFIG", key, body, identity=identity, if_match=if_match
    )


@router.post(
    "/operation-configs/{identity}/rollback",
    status_code=201,
    response_model=Mutation,
    response_model_exclude_unset=True,
)
def rollback(
    identity: UUID, body: ImpactMutation, user: CurrentUser, s: Service, key: Key, if_match: Match
):
    return s.mutate(
        user.user_id, "ROLLBACK_CONFIG", key, body, identity=identity, if_match=if_match
    )


@router.post(
    "/provider-versions/{identity}/verify",
    response_model=Mutation,
    response_model_exclude_unset=True,
)
def verify(identity: UUID, body: VerificationRequest, user: CurrentUser, s: Service, key: Key):
    return s.mutate(user.user_id, "VERIFY_PROVIDER", key, body, identity=identity)
