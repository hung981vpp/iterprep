"""Immutable, nonsecret transport contracts; no registry, reservation or activation logic."""

from collections.abc import Iterator, Mapping
from dataclasses import dataclass, field
from typing import Literal, Protocol
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, SecretStr, field_validator, model_validator

from app.agents.provider import Generated, ProviderError

# Model IDs are JSON body values, including gateway aliases with parentheses.
# URL destinations and credentials remain independently validated.
MODEL_ID_PATTERN = r"^(?:[A-Za-z0-9][A-Za-z0-9_.:/()-]*|@cf/[A-Za-z0-9_-]+/[A-Za-z0-9_.:-]+)$"


class Frozen(BaseModel):
    model_config = ConfigDict(
        extra="forbid", frozen=True, strict=True, allow_inf_nan=False, hide_input_in_errors=True
    )


class VersionRef(Frozen):
    id: UUID
    version: int = Field(ge=1)
    sha256: str = Field(pattern=r"^[0-9a-f]{64}$")
    environment: str = Field(pattern=r"^[a-z][a-z0-9_-]{0,31}$")


class ProviderRef(VersionRef):
    pass


class SecurityPolicyRef(VersionRef):
    pass


class BudgetPolicyRef(VersionRef):
    pass


class Limits(Frozen):
    # Technical ceilings, not operational budgets/defaults. Every field is explicit.
    connect_seconds: float = Field(gt=0, le=30)
    read_seconds: float = Field(gt=0, le=30)
    write_seconds: float = Field(gt=0, le=30)
    pool_seconds: float = Field(gt=0, le=30)
    dns_seconds: float = Field(gt=0, le=10)
    max_request_bytes: int = Field(ge=1, le=2 * 1024 * 1024)
    max_response_bytes: int = Field(ge=1, le=8 * 1024 * 1024)
    max_header_bytes: int = Field(ge=128, le=32 * 1024)
    max_json_depth: int = Field(ge=1, le=64)
    max_json_items: int = Field(ge=1, le=100000)
    max_concurrency: int = Field(ge=1, le=32)
    max_dns_addresses: int = Field(ge=1, le=64)
    max_embedding_batch: int = Field(ge=1, le=128)


class PrivateEndpoint(Frozen):
    """Exact signed Tailscale destination; no CIDRs or arbitrary private-network grants."""

    base_url: str
    purpose: Literal["GENERATION", "EMBEDDING"]
    peer_addresses: tuple[str, ...] = Field(min_length=1, max_length=8)

    @model_validator(mode="after")
    def exact_destination(self):
        from ipaddress import ip_address, ip_network
        from urllib.parse import urlsplit

        from .urls import canonical_url

        if canonical_url(self.base_url) != self.base_url:
            raise ValueError("Canonical destination required")
        host = urlsplit(self.base_url).hostname
        if not host.endswith(".ts.net") or len(host.split(".")) != 4:
            raise ValueError("Exact tailnet hostname required")
        addresses = tuple(ip_address(a) for a in self.peer_addresses)
        ranges = (ip_network("100.64.0.0/10"), ip_network("fd7a:115c:a1e0::/48"))
        if any(
            not any(a.version == n.version and a in n for n in ranges) or str(a) != raw
            for a, raw in zip(addresses, self.peer_addresses)
        ):
            raise ValueError("Canonical Tailscale peer literals required")
        if len(set(addresses)) != len(addresses):
            raise ValueError("Duplicate peer address")
        return self


def private_endpoint(base_url, purpose, policies):
    """Every pinned/admission/current policy must approve the same exact DNS set."""
    from .urls import canonical_url

    matches = []
    for policy in policies:
        found = [
            p
            for p in policy.private_endpoints
            if p.base_url == canonical_url(base_url) and p.purpose == purpose
        ]
        if len(found) != 1:
            return None
        matches.append(found[0])
    if not matches or any(set(m.peer_addresses) != set(matches[0].peer_addresses) for m in matches):
        return None
    return matches[0]


class SecurityPolicy(Frozen):
    private_endpoints: tuple[PrivateEndpoint, ...] = Field(default=(), max_length=16)
    ref: SecurityPolicyRef
    allowed_base_urls: tuple[str, ...] = Field(min_length=1, max_length=32)
    limits: Limits
    denied_networks: tuple[str, ...] = Field(max_length=64)

    @field_validator("denied_networks")
    @classmethod
    def networks(cls, values):
        from ipaddress import ip_network

        return tuple(str(ip_network(v, strict=True)) for v in values)

    @field_validator("allowed_base_urls")
    @classmethod
    def urls(cls, values):
        from .urls import canonical_url

        return tuple(canonical_url(v) for v in values)


class CallBudget(Frozen):
    ref: BudgetPolicyRef
    timeout_seconds: float = Field(gt=0, le=300)
    max_output_tokens: int = Field(ge=1, le=10000)


class ProviderSpec(Frozen):
    ref: ProviderRef
    security_ref: SecurityPolicyRef
    credential_id: UUID
    purpose: Literal["GENERATION", "EMBEDDING"]
    adapter: Literal["OPENAI_RESPONSES_V1", "OPENAI_CHAT_COMPLETIONS_V1", "OPENAI_EMBEDDINGS_V1"]
    profile: Literal["STANDARD_V1", "XINGCHI_RESPONSES_V1"]
    bearer_mode: Literal["REQUIRED", "OPTIONAL", "PROHIBITED"]
    base_url: str
    model: str = Field(pattern=MODEL_ID_PATTERN, max_length=200)
    dimensions: int | None = Field(default=None, ge=1, le=16000)
    dimensions_mode: Literal["EXPLICIT", "NATIVE"] | None = None
    embedding_space: VersionRef | None = None
    chat_token_parameter: Literal["max_completion_tokens", "max_tokens"] | None = None

    @field_validator("base_url")
    @classmethod
    def url(cls, value):
        from .urls import canonical_url

        return canonical_url(value)

    @model_validator(mode="after")
    def compatibility(self):
        if self.ref.environment != self.security_ref.environment:
            raise ValueError("Reference environment mismatch")
        embedding = self.adapter == "OPENAI_EMBEDDINGS_V1"
        if embedding != (self.purpose == "EMBEDDING"):
            raise ValueError("Adapter purpose mismatch")
        if embedding:
            if (
                self.dimensions is None
                or self.dimensions_mode is None
                or self.embedding_space is None
            ):
                raise ValueError("Explicit embedding-space contract required")
            if self.embedding_space.environment != self.ref.environment:
                raise ValueError("Embedding environment mismatch")
        elif any(
            x is not None for x in (self.dimensions, self.dimensions_mode, self.embedding_space)
        ):
            raise ValueError("Generation cannot bind embedding fields")
        chat = self.adapter == "OPENAI_CHAT_COMPLETIONS_V1"
        if chat != (self.chat_token_parameter is not None):
            raise ValueError("Explicit Chat token parameter required only for Chat")
        is_xingchi = self.base_url == "https://api.xingchiapi.com/v1"
        if self.profile == "XINGCHI_RESPONSES_V1":
            if not is_xingchi or self.adapter != "OPENAI_RESPONSES_V1":
                raise ValueError("Vendor profile destination/protocol mismatch")
        elif is_xingchi or self.bearer_mode != "REQUIRED":
            raise ValueError("Standard profile requires bearer; vendor needs reviewed profile")
        return self


@dataclass(frozen=True, slots=True)
class Credentials:
    """Trusted in-memory injection only. A2 owns encrypted persistence and resolution."""

    id: UUID
    provider_ref: ProviderRef
    purpose: Literal["GENERATION", "EMBEDDING"]
    base_url: str
    bearer: SecretStr | None = field(default=None, repr=False)
    vendor: SecretStr | None = field(default=None, repr=False)

    def __post_init__(self):
        from .urls import canonical_url

        if (
            type(self.id) is not UUID
            or type(self.provider_ref) is not ProviderRef
            or (self.purpose not in ("GENERATION", "EMBEDDING"))
        ):
            raise ProviderError("invalid_credentials")
        object.__setattr__(self, "base_url", canonical_url(self.base_url))

    def headers(self, spec: ProviderSpec) -> list[tuple[bytes, bytes]]:
        if (self.id, self.provider_ref, self.purpose, self.base_url) != (
            spec.credential_id,
            spec.ref,
            spec.purpose,
            spec.base_url,
        ):
            raise ProviderError("credential_binding_mismatch")
        values = []
        for secret in (self.bearer, self.vendor):
            if secret is not None:
                if not isinstance(secret, SecretStr):
                    raise ProviderError("invalid_credentials")
                value = secret.get_secret_value()
                if (
                    not value
                    or len(value) > 8192
                    or any(ord(c) < 33 or ord(c) > 126 for c in value)
                ):
                    raise ProviderError("invalid_credentials")
        if spec.bearer_mode == "REQUIRED" and self.bearer is None:
            raise ProviderError("credentials_required")
        if spec.bearer_mode == "PROHIBITED" and self.bearer is not None:
            raise ProviderError("credentials_prohibited")
        if self.bearer is not None:
            values.append((b"Authorization", b"Bearer " + self.bearer.get_secret_value().encode()))
        if spec.profile == "XINGCHI_RESPONSES_V1":
            if self.vendor is None:
                raise ProviderError("vendor_credentials_required")
            values.append(
                (b"x-openai-actor-authorization", self.vendor.get_secret_value().encode())
            )
        elif self.vendor is not None:
            raise ProviderError("vendor_credentials_prohibited")
        return values


class ProviderResponseError(ProviderError):
    """Legacy-compatible error code/usage plus optional validated upstream correlation."""

    def __init__(self, code, retryable=False, usage=None, *, request_id: str | None = None):
        super().__init__(code, retryable, usage)
        self.request_id = request_id


@dataclass(frozen=True, eq=False)
class TransportResponse(Mapping):
    """Business JSON plus a safe optional provider ID; no raw header/trace surface."""

    body: dict = field(repr=False)
    provider_request_id: str | None = field(default=None, repr=False)

    def __getitem__(self, key):
        return self.body[key]

    def __iter__(self) -> Iterator:
        return iter(self.body)

    def __len__(self) -> int:
        return len(self.body)

    def failure(self, code: str, retryable=False, usage=None) -> ProviderResponseError:
        return ProviderResponseError(code, retryable, usage, request_id=self.provider_request_id)


@dataclass(frozen=True)
class Embedded:
    vectors: tuple[tuple[float, ...], ...]
    usage: dict
    request_id: str | None = None


class GenerationAdapter(Protocol):
    def generate(self, payload: dict, *, kind: str, budget: CallBudget) -> Generated: ...


class EmbeddingAdapter(Protocol):
    def embed(self, texts: tuple[str, ...], *, budget: CallBudget) -> Embedded: ...
