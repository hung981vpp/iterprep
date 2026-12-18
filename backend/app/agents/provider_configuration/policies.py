"""Signed, immutable operator registries; no provider/config bootstrap dependency."""

import hashlib
import json
import time
from datetime import datetime
from pathlib import Path
from typing import Literal
from uuid import UUID

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
from pydantic import Field, model_validator

from app.agents.provider_transport.contracts import (
    MODEL_ID_PATTERN,
    Frozen,
    Limits,
    PrivateEndpoint,
    ProviderRef,
)
from app.agents.provider_transport.urls import canonical_url

from .crypto import ControlError, canonical, decode


class ActorScope(Frozen):
    kind: Literal["ADMIN_ALLOWLIST_V1", "SUBJECT_ALLOWLIST_V1"]
    actor_ids: tuple[UUID, ...] = Field(min_length=1, max_length=100)

    @model_validator(mode="after")
    def canonical_actors(self):
        if len(set(self.actor_ids)) != len(self.actor_ids) or list(self.actor_ids) != sorted(
            self.actor_ids, key=str
        ):
            raise ValueError("Unique sorted actor IDs required")
        return self


class Permit(Frozen):
    id: UUID
    provider_id: UUID
    candidate_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    environment: str = Field(pattern=r"^[a-z][a-z0-9_-]{0,31}$")
    model: str = Field(pattern=MODEL_ID_PATTERN, max_length=200)
    actor_scope: ActorScope
    evidence_class: Literal["LIVE_COMPATIBILITY"]
    valid_from: int = Field(gt=0)
    max_calls: int = Field(ge=1, le=1000000)
    unit_definition_id: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9_.-]{0,79}$")
    purpose: Literal["GENERATION", "EMBEDDING"]
    expires_at: int = Field(gt=0)
    max_units: int = Field(ge=1, le=1000000000)
    # Provenance is an operator attestation, not inferred from a synthetic test.
    authorization_ref: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9_.:/-]{0,199}$")
    backend_access_approved: Literal[True]
    data_use_approved: Literal[True]


class Common(Frozen):
    schema_version: Literal[1]
    id: UUID
    policy_key: UUID
    version: int = Field(ge=1)
    environment: str = Field(pattern=r"^[a-z][a-z0-9_-]{0,31}$")
    valid_from: int = Field(gt=0)
    valid_until: int = Field(gt=0)
    provenance: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9_.:/-]{0,199}$")

    @model_validator(mode="after")
    def interval(self):
        if self.valid_until <= self.valid_from:
            raise ValueError("Invalid policy interval")
        return self


class ProviderAcceptance(Frozen):
    """Operator-signed eligibility grant; never a caller's claimed test outcome."""

    id: UUID
    provider: ProviderRef
    credential_id: UUID
    purpose: Literal["GENERATION", "EMBEDDING"]
    data_scope: Literal["TEST", "OPERATIONAL"]
    actor_scope: ActorScope
    checks: dict[str, UUID]
    valid_from: int = Field(gt=0)
    valid_until: int = Field(gt=0)
    authorization_ref: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9_.:/-]{0,199}$")
    backend_access_approved: Literal[True]
    data_use_approved: Literal[True]
    capability_review_ref: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9_.:/-]{0,199}$")
    strict_schema_approved: Literal[True] | None = None
    embedding_contract_approved: Literal[True] | None = None

    @model_validator(mode="after")
    def coverage(self):
        expected = (
            {"PLAN", "GENERATE"}
            if self.purpose == "GENERATION"
            else {"EMBEDDING_SINGLE", "EMBEDDING_BATCH"}
        )
        if (
            set(self.checks) != expected
            or len(set(self.checks.values())) != len(expected)
            or self.valid_until <= self.valid_from
            or self.actor_scope.kind != "ADMIN_ALLOWLIST_V1"
            or self.purpose == "GENERATION"
            and self.strict_schema_approved is not True
            or self.purpose == "EMBEDDING"
            and self.embedding_contract_approved is not True
            or self.data_scope == "TEST"
            and not self.provider.environment.startswith("test_")
        ):
            raise ValueError("Explicit independent capability coverage required")
        return self


class SecurityDocument(Common):
    private_endpoints: tuple[PrivateEndpoint, ...] = Field(default=(), max_length=16)
    kind: Literal["SECURITY"]
    allowed_base_urls: tuple[str, ...] = Field(min_length=1, max_length=32)
    allowed_profiles: tuple[Literal["STANDARD_V1", "XINGCHI_RESPONSES_V1"], ...] = Field(
        min_length=1, max_length=2
    )
    limits: Limits
    denied_networks: tuple[str, ...] = Field(max_length=64)
    provider_acceptances: tuple[ProviderAcceptance, ...] = Field(default=(), max_length=100)

    @model_validator(mode="after")
    def endpoints(self):
        from ipaddress import ip_network

        if any(canonical_url(u) != u for u in self.allowed_base_urls):
            raise ValueError("Canonical endpoints required")
        if len({(p.base_url, p.purpose) for p in self.private_endpoints}) != len(
            self.private_endpoints
        ) or any(p.base_url not in self.allowed_base_urls for p in self.private_endpoints):
            raise ValueError("Private endpoint must be unique and allowlisted")
        for network in self.denied_networks:
            ip_network(network, strict=True)
        if len({a.id for a in self.provider_acceptances}) != len(self.provider_acceptances) or any(
            a.provider.environment != self.environment
            or a.valid_from < self.valid_from
            or a.valid_until > self.valid_until
            for a in self.provider_acceptances
        ):
            raise ValueError("Acceptance scope or validity mismatch")
        return self


class BudgetDocument(Common):
    # V1 unscoped permits remain historical data; they cannot authorize admission.
    schema_version: Literal[2]
    kind: Literal["BUDGET"]
    budget_class: Literal["PROVIDER_TEST", "AI_EXECUTION", "INGESTION"]
    accounting_scope: Literal["ENVIRONMENT_CLASS_V1"]
    unit_definition_id: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9_.-]{0,79}$")
    window_seconds: int = Field(ge=60, le=2592000)
    global_units: int = Field(ge=1, le=1000000000)
    subject_units: int = Field(ge=1, le=1000000000)
    global_concurrent: int = Field(ge=1, le=1000)
    subject_concurrent: int = Field(ge=1, le=100)
    max_reservation_units: int = Field(ge=1, le=1000000)
    max_calls: Literal[1]
    deadline_seconds: int = Field(ge=1, le=300)
    permits: tuple[Permit, ...] = Field(max_length=100)

    @model_validator(mode="after")
    def bounds(self):
        if (
            self.subject_units > self.global_units
            or self.max_reservation_units > self.subject_units
        ):
            raise ValueError("Invalid budget bounds")
        if len({p.id for p in self.permits}) != len(self.permits) or len(
            {p.authorization_ref for p in self.permits}
        ) != len(self.permits):
            raise ValueError("Duplicate permit authorization")
        if self.budget_class == "PROVIDER_TEST" and any(
            p.actor_scope.kind != "ADMIN_ALLOWLIST_V1" for p in self.permits
        ):
            raise ValueError("Provider tests require admin-scoped permits")
        if any(
            p.environment != self.environment
            or p.expires_at <= p.valid_from
            or p.unit_definition_id != self.unit_definition_id
            for p in self.permits
        ):
            raise ValueError("Invalid permit scope or interval")
        return self


class SignedPolicy(Frozen):
    document: str = Field(min_length=1, max_length=32768)
    sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    signing_key_id: str = Field(pattern=r"^[a-zA-Z0-9_.-]{1,80}$")
    signature: str = Field(min_length=1, max_length=128)


class PolicyTrust:
    def __init__(self, directory: str, environment: str):
        self.directory = Path(directory) if directory else None
        self.environment = environment

    def verify(self, signed: SignedPolicy, *, require_current=True):
        try:
            raw = signed.document.encode("ascii")
            document = json.loads(raw)
            if canonical(document) != raw or hashlib.sha256(raw).hexdigest() != signed.sha256:
                raise ValueError()
            cls = {"SECURITY": SecurityDocument, "BUDGET": BudgetDocument}[document["kind"]]
            policy = cls.model_validate_json(raw)
            if policy.environment != self.environment or self.directory is None:
                raise ValueError()
            # The operator mounts a directory, permitting atomic trust-file updates.
            path = self.directory / "trust.json"
            if path.is_symlink() or path.stat().st_size > 65536:
                raise ValueError()
            trusted = json.loads(path.read_bytes())[signed.signing_key_id]
            if (
                trusted["state"] != "TRUSTED"
                or policy.environment not in trusted["environments"]
                or policy.kind not in trusted["kinds"]
            ):
                raise ValueError()
            key = Ed25519PublicKey.from_public_bytes(decode(trusted["public_key"]))
            key.verify(decode(signed.signature), b"ITERPREP_POLICY_V1\0" + raw)
            if require_current and not policy.valid_from <= int(time.time()) < policy.valid_until:
                raise ValueError()
            return policy
        except Exception:
            raise ControlError("operator_policy_unavailable", 503) from None

    def check_row(self, row, *, require_current=True):
        if not row or row["state"] != "AVAILABLE":
            raise ControlError("operator_policy_unavailable", 503)
        return self.verify(
            SignedPolicy.model_validate(
                {key: row[key] for key in ("document", "sha256", "signing_key_id", "signature")}
            ),
            require_current=require_current,
        )


def permits_provider(security: SecurityDocument, draft):
    if (
        draft.base_url not in security.allowed_base_urls
        or draft.profile not in security.allowed_profiles
    ):
        raise ControlError("provider_destination_not_allowed", 422)
    limits = draft.limits.model_dump()
    if any(value > security.limits.model_dump()[key] for key, value in limits.items()):
        raise ControlError("provider_limits_exceed_policy", 422)


def validate_test_policy(
    policy, provider, actor, permit_id, units: int, admitted_at: datetime, deadline: datetime
):
    """Pure validation using one proposed database deadline, not the host wall clock."""
    start, end = admitted_at.timestamp(), deadline.timestamp()
    if end <= start or not policy.valid_from <= start or policy.valid_until < end:
        raise ControlError("policy_deadline_not_covered")
    if isinstance(policy, SecurityDocument):
        return
    if policy.budget_class != "PROVIDER_TEST":
        raise ControlError("budget_class_mismatch")
    permit = next((p for p in policy.permits if p.id == permit_id), None)
    if permit is None:
        raise ControlError("live_permit_unavailable")
    if (
        str(permit.provider_id) != str(provider["id"])
        or permit.candidate_sha256 != provider["config_sha256"]
        or permit.environment != provider["environment"]
        or permit.purpose != provider["purpose"]
        or permit.model != provider["config"]["model"]
        or actor not in permit.actor_scope.actor_ids
        or permit.evidence_class != "LIVE_COMPATIBILITY"
        or units > permit.max_units
    ):
        raise ControlError("live_permit_scope_mismatch")
    if not permit.valid_from <= start or permit.expires_at < end:
        raise ControlError("permit_deadline_not_covered")
