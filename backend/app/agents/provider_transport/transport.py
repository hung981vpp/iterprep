"""Single-attempt bounded JSON HTTP over the pinned HTTPCore backend, never the SDK."""

import json
import math
import ssl
import threading
import time
from urllib.parse import urlsplit

import certifi
import httpcore

from app.agents.provider import ProviderError

from .contracts import CallBudget, Credentials, Limits, ProviderSpec, SecurityPolicy
from .network import SYSTEM_RESOLVER, Deadline, PinnedBackend, Resolver


def _pairs(rows):
    obj = {}
    for key, value in rows:
        if key in obj:
            raise ValueError("Duplicate JSON key")
        obj[key] = value
    return obj


def _number(text, convert):
    # V1 numeric wire profile bounds embedding-response estimates before a paid call.
    if len(text) > 64:
        raise ValueError("JSON number too long")
    value = convert(text)
    if isinstance(value, float) and not math.isfinite(value):
        raise ValueError("Nonfinite JSON")
    return value


def _constant(value):
    raise ValueError("Nonfinite JSON")


def _shape(value, limits: Limits):
    todo, count = [(value, 1)], 0
    while todo:
        node, depth = todo.pop()
        count += 1
        if count > limits.max_json_items or depth > limits.max_json_depth:
            raise ValueError("JSON resource limit")
        if type(node) is dict:
            if any(type(k) is not str for k in node):
                raise ValueError("String JSON keys required")
            if len(node) + count > limits.max_json_items:
                raise ValueError("JSON resource limit")
            todo.extend((v, depth + 1) for v in node.values())
        elif type(node) in (list, tuple):
            if len(node) + count > limits.max_json_items:
                raise ValueError("JSON resource limit")
            todo.extend((v, depth + 1) for v in node)
        elif type(node) is float and not math.isfinite(node):
            raise ValueError("Nonfinite JSON")
        elif type(node) not in (str, int, float, bool, type(None)):
            raise ValueError("Unsupported JSON value")
        elif isinstance(node, str) and len(node) > limits.max_response_bytes:
            raise ValueError("JSON string too large")


def encode_json(value: dict, limits: Limits) -> bytes:
    try:
        _shape(value, limits)
        data = json.dumps(
            value, ensure_ascii=False, allow_nan=False, separators=(",", ":")
        ).encode()
    except (ValueError, TypeError, OverflowError, RecursionError, UnicodeError):
        raise ProviderError("provider_invalid_structure") from None
    if len(data) > limits.max_request_bytes:
        raise ProviderError("provider_request_too_large")
    return data


def decode_json(data: bytes, limits: Limits):
    try:
        if len(data) > limits.max_response_bytes:
            raise ValueError
        text = data.decode("utf-8")
        depth, quoted, escaped = 0, False, False
        for ch in text:
            if quoted:
                if escaped:
                    escaped = False
                elif ch == "\\":
                    escaped = True
                elif ch == '"':
                    quoted = False
            elif ch == '"':
                quoted = True
            elif ch in "{[":
                depth += 1
                if depth > limits.max_json_depth:
                    raise ValueError
            elif ch in "}]":
                depth -= 1
        value = json.loads(
            text,
            object_pairs_hook=_pairs,
            parse_constant=_constant,
            parse_int=lambda t: _number(t, int),
            parse_float=lambda t: _number(t, float),
        )
        _shape(value, limits)
        return value
    except (ValueError, TypeError, OverflowError, RecursionError, UnicodeError):
        raise ProviderError("provider_invalid_structure") from None


class SecureTransport:
    def __init__(
        self,
        policy: SecurityPolicy,
        *,
        resolver: Resolver = SYSTEM_RESOLVER,
        ssl_context: ssl.SSLContext | None = None,
    ):
        # The caller is trusted composition, not an HTTP request. A2/A3 will resolve policies.
        self.policy = policy
        self.resolver = resolver
        self.context = ssl_context or ssl.create_default_context(cafile=certifi.where())
        if (
            not self.context.check_hostname
            or self.context.verify_mode != ssl.CERT_REQUIRED
            or self.context.minimum_version < ssl.TLSVersion.TLSv1_2
        ):
            raise ProviderError("provider_tls_policy")
        self.slots = threading.BoundedSemaphore(policy.limits.max_concurrency)

    def post(
        self,
        spec: ProviderSpec,
        credentials: Credentials,
        path: str,
        body: dict,
        budget: CallBudget,
    ) -> dict:
        limits = self.policy.limits
        deadline = Deadline(time.monotonic() + budget.timeout_seconds)
        if (
            spec.security_ref != self.policy.ref
            or spec.base_url not in self.policy.allowed_base_urls
            or budget.ref.environment != spec.ref.environment
        ):
            raise ProviderError("provider_policy_mismatch")
        expected_path = {
            "OPENAI_RESPONSES_V1": "responses",
            "OPENAI_CHAT_COMPLETIONS_V1": "chat/completions",
            "OPENAI_EMBEDDINGS_V1": "embeddings",
        }[spec.adapter]
        if path != expected_path:
            raise ProviderError("provider_destination_mismatch")
        # Validate bindings and body before even resolving DNS. There is no arbitrary-header port.
        headers = [
            (b"Content-Type", b"application/json"),
            (b"Accept", b"application/json"),
            (b"Accept-Encoding", b"identity"),
            (b"Connection", b"close"),
            *credentials.headers(spec),
        ]
        data = encode_json(body, limits)
        headers.extend(
            [
                (b"Host", urlsplit(spec.base_url).hostname.encode("ascii")),
                (b"Content-Length", str(len(data)).encode("ascii")),
            ]
        )
        if sum(len(k) + len(v) + 4 for k, v in headers) > limits.max_header_bytes:
            raise ProviderError("provider_headers_too_large")
        if not self.slots.acquire(timeout=deadline.left(limits.pool_seconds)):
            raise ProviderError("provider_busy", True)
        try:
            backend = PinnedBackend(
                urlsplit(spec.base_url).hostname,
                self.resolver,
                deadline,
                limits,
                self.policy.denied_networks,
            )
            # HTTPCore does not read proxy env/cookies; no redirect layer or SDK is involved.
            with httpcore.ConnectionPool(
                ssl_context=self.context,
                network_backend=backend,
                proxy=None,
                retries=0,
                http1=True,
                http2=False,
                max_connections=1,
                max_keepalive_connections=0,
            ) as pool:
                timeouts = {
                    k: deadline.left(v)
                    for k, v in {
                        "connect": limits.connect_seconds,
                        "read": limits.read_seconds,
                        "write": limits.write_seconds,
                        "pool": limits.pool_seconds,
                    }.items()
                }
                with pool.stream(
                    "POST",
                    spec.base_url + "/" + path,
                    headers=headers,
                    content=data,
                    extensions={"timeout": timeouts},
                ) as response:
                    if (
                        sum(len(k) + len(v) + 4 for k, v in response.headers)
                        > limits.max_header_bytes
                    ):
                        raise ProviderError("provider_headers_too_large")
                    if 300 <= response.status < 400:
                        raise ProviderError("provider_redirect")
                    head = {}
                    for k, v in response.headers:
                        name = k.lower()
                        if name in (b"content-type", b"content-encoding", b"content-length"):
                            if name in head:
                                raise ProviderError("provider_protocol")
                            head[name] = v.lower()
                    if head.get(b"content-encoding", b"identity") != b"identity":
                        raise ProviderError("provider_compressed_response")
                    if (
                        head.get(b"content-type", b"").split(b";", 1)[0].strip()
                        != b"application/json"
                    ):
                        raise ProviderError("provider_content_type")
                    length = head.get(b"content-length")
                    if length is not None and (
                        not length.isdigit() or int(length) > limits.max_response_bytes
                    ):
                        raise ProviderError("provider_response_too_large")
                    raw = bytearray()
                    for part in response.iter_stream():
                        if len(raw) + len(part) > limits.max_response_bytes:
                            raise ProviderError("provider_response_too_large")
                        raw.extend(part)
                        deadline.left(limits.read_seconds)
                    value = decode_json(bytes(raw), limits)
                    deadline.left(limits.read_seconds)
                    if response.status != 200:
                        self._error(response.status, value)
                    if not isinstance(value, dict):
                        raise ProviderError("provider_invalid_structure")
                    return value
        except ProviderError:
            raise
        except (httpcore.TimeoutException, TimeoutError):
            raise ProviderError("provider_timeout", True) from None
        except (httpcore.RemoteProtocolError, httpcore.LocalProtocolError):
            raise ProviderError("provider_protocol") from None
        except (httpcore.NetworkError, OSError):
            raise ProviderError("provider_connection", True) from None
        finally:
            self.slots.release()

    @staticmethod
    def _error(status, value):
        error = value.get("error", {}) if isinstance(value, dict) else {}
        code = error.get("code") if isinstance(error, dict) else None
        if status in (401, 403):
            raise ProviderError("provider_auth")
        if status == 402 or code == "insufficient_quota":
            raise ProviderError("provider_quota")
        if status == 429:
            raise ProviderError("provider_rate_limit", True)
        if status >= 500:
            raise ProviderError("provider_server", True)
        if status in (404, 405, 415) or code in (
            "unsupported_parameter",
            "unsupported_value",
            "model_not_found",
            "unsupported_model",
        ):
            raise ProviderError("provider_unsupported_capability")
        raise ProviderError("provider_request")
