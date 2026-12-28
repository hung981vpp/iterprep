"""Strict control-plane inputs. All authority references are explicit and versioned."""

from typing import Annotated, Literal, get_args
from uuid import UUID

from pydantic import Field, SecretStr, field_validator, model_validator

from app.agents.provider_transport.contracts import (
    MODEL_ID_PATTERN,
    Frozen,
    Limits,
    ProviderSpec,
    SecurityPolicyRef,
)
from app.agents.provider_transport.urls import canonical_url


class RequestModel(Frozen):
    @field_validator(
        "id",
        "provider_key",
        "parent_id",
        "security_policy_ref",
        "budget_policy_id",
        "permit_id",
        "source_id",
        "generation_provider_id",
        "embedding_provider_id",
        "execution_budget_id",
        "acceptance_id",
        mode="before",
        check_fields=False,
    )
    @classmethod
    def json_identifiers(cls, value, info):
        # FastAPI validates Python dictionaries, unlike model_validate_json. Accept only
        # canonical JSON UUID strings; retain strict numbers, booleans and all other types.
        annotation = cls.model_fields[info.field_name].annotation
        if isinstance(value, str) and (annotation is UUID or UUID in get_args(annotation)):
            parsed = UUID(value)
            if str(parsed) != value:
                raise ValueError("Canonical UUID required")
            return parsed
        if annotation is SecurityPolicyRef and isinstance(value, dict):
            import json

            return SecurityPolicyRef.model_validate_json(json.dumps(value))
        return value


class NewCredential(RequestModel):
    mode: Literal["replace"]
    bearer: SecretStr | None = None
    vendor: SecretStr | None = None

    @field_validator("bearer", "vendor")
    @classmethod
    def secret(cls, value):
        if value is not None:
            raw = value.get_secret_value()
            if (
                not raw
                or raw == "********"
                or len(raw) > 8192
                or any(ord(c) < 33 or ord(c) > 126 for c in raw)
            ):
                raise ValueError("Invalid credential")
        return value


class ReuseCredential(RequestModel):
    mode: Literal["reuse"]
    id: UUID


class ProviderDraft(RequestModel):
    data_scope: Literal["TEST", "OPERATIONAL"] = "OPERATIONAL"
    provider_key: UUID
    parent_id: UUID | None = None
    purpose: Literal["GENERATION", "EMBEDDING"]
    base_url: str
    adapter: Literal["OPENAI_RESPONSES_V1", "OPENAI_CHAT_COMPLETIONS_V1", "OPENAI_EMBEDDINGS_V1"]
    profile: Literal["STANDARD_V1", "XINGCHI_RESPONSES_V1"]
    bearer_mode: Literal["REQUIRED", "OPTIONAL", "PROHIBITED"]
    model: str = Field(pattern=MODEL_ID_PATTERN, max_length=200)
    credential: Annotated[NewCredential | ReuseCredential, Field(discriminator="mode")]
    security_policy_ref: SecurityPolicyRef
    limits: Limits
    embedding_space_id: str | None = Field(default=None, min_length=1, max_length=200)
    dimensions: int | None = Field(default=None, ge=1, le=16000)
    dimensions_mode: Literal["EXPLICIT", "NATIVE"] | None = None
    chat_token_parameter: Literal["max_completion_tokens", "max_tokens"] | None = None
    reason: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9 _.,:-]{0,199}$")

    @field_validator("base_url")
    @classmethod
    def url(cls, value):
        from app.agents.provider import ProviderError

        try:
            return canonical_url(value)
        except ProviderError:
            raise ValueError("Invalid provider URL") from None

    @model_validator(mode="after")
    def shape(self):
        # Reuse A1's exact profile boundary without installing a live provider.
        from app.agents.provider_transport.contracts import ProviderRef, VersionRef

        ref = ProviderRef(
            id=self.provider_key,
            version=1,
            sha256="0" * 64,
            environment=self.security_policy_ref.environment,
        )
        spec = ProviderSpec(
            ref=ref,
            security_ref=self.security_policy_ref,
            credential_id=self.provider_key,
            purpose=self.purpose,
            adapter=self.adapter,
            profile=self.profile,
            bearer_mode=self.bearer_mode,
            base_url=self.base_url,
            model=self.model,
            dimensions=self.dimensions,
            dimensions_mode=self.dimensions_mode,
            embedding_space=VersionRef(**ref.model_dump()) if self.embedding_space_id else None,
            chat_token_parameter=self.chat_token_parameter,
        )
        if isinstance(self.credential, NewCredential):
            from app.agents.provider import ProviderError
            from app.agents.provider_transport.contracts import Credentials

            try:
                Credentials(
                    self.provider_key,
                    ref,
                    self.purpose,
                    self.base_url,
                    self.credential.bearer,
                    self.credential.vendor,
                ).headers(spec)
            except ProviderError:
                raise ValueError("Invalid credential profile") from None
        return self


class ModelCatalogRequest(RequestModel):
    base_url: str
    bearer: SecretStr

    @field_validator("base_url")
    @classmethod
    def url(cls, value):
        return ProviderDraft.url(value)

    @field_validator("bearer")
    @classmethod
    def credential(cls, value):
        return NewCredential.secret(value)


class ConnectionSetupRequest(RequestModel):
    pass


class TestRequest(RequestModel):
    probe_kind: Literal["PLAN", "GENERATE", "EMBEDDING_SINGLE", "EMBEDDING_BATCH"] | None = None
    budget_policy_id: UUID
    permit_id: UUID
    reservation_units: int = Field(ge=1, le=1000000)
    deadline_seconds: int = Field(ge=1, le=300)
    reason: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9 _.,:-]{0,199}$")


class ImpactMutation(RequestModel):
    confirmation_token: str = Field(min_length=1, max_length=4096)
    acknowledged_maximum: int = Field(ge=0)
    reason: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9 _.,:-]{0,199}$")


class ConfigDraft(RequestModel):
    source_id: UUID
    # A2 can record exact proposed references, but no A3/A4 runtime binding is activated.
    generation_provider_id: UUID | None = None
    embedding_provider_id: UUID | None = None
    execution_budget_id: UUID | None = None
    reason: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9 _.,:-]{0,199}$")


class Reason(RequestModel):
    reason: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9 _.,:-]{0,199}$")


class VerificationRequest(RequestModel):
    security_policy_ref: SecurityPolicyRef
    acceptance_id: UUID
    reason: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9 _.,:-]{0,199}$")
