"""Allowlisted response envelopes: no raw settings, credential envelopes or contexts."""

from typing import Literal

from pydantic import BaseModel, ConfigDict, Field

from app.agents.provider_transport.contracts import Limits


class Safe(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, hide_input_in_errors=True)


class Epochs(Safe):
    policy_epoch: int
    operation_epoch: int
    catalog_epoch: int


class ModelCatalog(Safe):
    models: list[str] = Field(max_length=2000)


class ConnectionCheck(Safe):
    provider_id: str
    status: Literal["CONNECTED"]
    model: str
    model_count: int = Field(ge=1, le=2000)
    checked_at: str


class ConnectionSetup(Safe):
    id: str
    provider_id: str
    status: Literal["QUEUED", "RUNNING", "SUCCEEDED", "FAILED"]
    phase: Literal["PREPARING", "TESTING", "VERIFYING", "ACTIVATING", "DONE"]
    result_code: str | None
    active_config_id: str | None


class Provider(Safe):
    enabled_for_app: bool = False
    id: str
    provider_key: str
    version: int
    state: Literal["DRAFT", "VERIFIED", "RETIRED", "REVOKED"]
    purpose: Literal["GENERATION", "EMBEDDING"]
    created_at: str
    config_fingerprint: str
    base_url: str
    model: str
    adapter: str
    profile: str
    credential_id: str
    credential_configured: bool
    credential_display: Literal["********"]
    credential_state: Literal["STAGED", "USABLE", "REVOKED"]
    capabilities: Literal["UNKNOWN", "VERIFIED_TEST", "LIVE_COMPATIBILITY"]
    data_scope: Literal["TEST", "OPERATIONAL"] | None = None
    verification_ref: dict | None = None
    activation_blockers: list[str]


class PinnedProvider(Safe):
    id: str
    version: int
    sha256: str
    state: str


class Ref(Safe):
    id: str
    version: int
    sha256: str
    environment: str


class Budget(Safe):
    ref: Ref
    state: str


class Configuration(Safe):
    id: str
    version: int
    status: Literal["DRAFT", "ACTIVE", "RETIRED"]
    created_at: str
    fingerprint: str
    ai_contract: Literal["ai-v1", "ai-v2"] | None
    data_scope: Literal["TEST", "OPERATIONAL"] | None = None
    source_config_id: str | None = None
    provider_refs: dict[str, PinnedProvider]
    execution_budget: Budget | None
    usable_for_v2: bool
    blockers: list[str]


class Policy(Safe):
    ref: Ref | None = None
    status: Literal["AVAILABLE", "BLOCKED"]
    signature: Literal["VALID"] | None = None
    reason: Literal["POLICY_UNAVAILABLE"] | None = None
    limits: Limits | None = None


class Job(Safe):
    id: str
    status: Literal["QUEUED", "RUNNING", "SUCCEEDED", "FAILED", "EXPIRED", "CANCELLED"]
    deadline_at: str
    evidence_class: Literal["LIVE_COMPATIBILITY"]
    result_code: (
        Literal[
            "cancelled",
            "deadline_expired",
            "policy_revoked",
            "owner_unavailable",
            "provider_unavailable",
            "budget_unavailable",
            "pins_mismatch",
            "attempt_limit",
            "outcome_unknown",
            "execution_not_authorized",
            "probe_succeeded",
            "synthetic_contract_only",
            "provider_failed",
            "key_unavailable",
            "source_config_unavailable",
        ]
        | None
    )
    reserved_units: int
    unit_definition_id: str


class Counts(Safe):
    learner_jobs: int
    plans: int
    admin_jobs: int
    total: int


class IndexAvailability(Safe):
    status: Literal["UNAVAILABLE", "IMPLEMENTED"]
    reason: Literal["A4_NOT_IMPLEMENTED", "EXACT_INDEX_AND_LIVE_ACCEPTANCE_REQUIRED"]


class Gate(Safe):
    name: str
    status: Literal["PASS", "BLOCKED", "NOT_RUN", "NOT_APPLICABLE"]
    reason: str


class Read(Safe):
    read_at: str
    snapshot_ref: Epochs
    current: Configuration | None = None
    state: Literal["ACTIVE", "NO_ACTIVE_CONFIG"] | None = None
    etag: str | None = None
    provider: Provider | None = None
    configuration: Configuration | None = None
    job: Job | None = None
    items: list[Provider | Configuration] | None = None
    next_cursor: str | None = None
    execution_available: Literal[False] | None = None
    blocker: str | None = None
    environment: str | None = None
    policies: dict[str, Policy | None] | None = None
    policy_epoch: int | None = None
    control_plane_ready: bool | None = None
    can_create_provider_draft: bool | None = None
    can_queue_live_test: Literal[False] | None = None
    test_admission_configured: bool | None = None
    can_activate_ai: bool | None = None
    ready_for_activation: bool | None = None
    ready_for_new_work: bool | None = None
    blockers: list[str] | None = None
    gates: list[Gate] | None = None
    pinned_refs: dict[str, Ref] | None = None
    indexes: IndexAvailability | None = None
    action: Literal["RETIRE", "REVOKE", "ACTIVATE", "ROLLBACK"] | None = None
    target_id: str | None = None
    counts: Counts | None = None
    confirmation_token: str | None = None
    expires_at: int | None = None


class Mutation(Safe):
    id: str
    source_config_id: str | None = None
    version: int | None = None
    state: Literal["DRAFT", "RETIRED", "REVOKED", "VERIFIED"] | None = None
    status: Literal["DRAFT", "QUEUED", "CANCELLED", "ACTIVE"] | None = None
    verification_ref: dict | None = None
    data_scope: Literal["TEST", "OPERATIONAL"] | None = None
    config_fingerprint: str | None = None
    credential_id: str | None = None
    credential_configured: bool | None = None
    credential_display: Literal["********"] | None = None
    execution_available: Literal[False] | None = None
    blocker: Literal["A3_WORKER_NOT_IMPLEMENTED", "A6_LIVE_AUTHORIZATION_REQUIRED"] | None = None
