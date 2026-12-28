"""Single-attempt bounded JSON HTTP over the pinned HTTPCore backend, never the SDK."""

import json
import math
import re
import ssl
import threading
import time
from urllib.parse import urlsplit
from uuid import uuid4

import httpcore
from pydantic import SecretStr

from app.agents.provider import ProviderError

from .contracts import (
    MODEL_ID_PATTERN,
    CallBudget,
    Credentials,
    Limits,
    ProviderResponseError,
    ProviderSpec,
    SecurityPolicy,
    TransportResponse,
)
from .diagnostics import diagnostic, protected_trace_scope
from .network import SYSTEM_RESOLVER, Deadline, PinnedBackend, Resolver
from .tls import client_context, validate_context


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


def _provider_request_id(headers, credentials: Credentials) -> str | None:
    values = [value for name, value in headers if name.lower() in (b"x-request-id", b"request-id")]
    if len(values) != 1 or not 1 <= len(values[0]) <= 128:
        return None
    try:
        value = values[0].decode("ascii")
    except UnicodeError:
        return None
    if re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}", value) is None:
        return None
    # Even syntactically valid metadata must not reflect the credentials we sent.
    if any(
        secret and secret.get_secret_value() in value
        for secret in (credentials.bearer, credentials.vendor)
    ):
        return None
    return value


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
        self.context = ssl_context if ssl_context is not None else client_context()
        validate_context(self.context)
        self.slots = threading.BoundedSemaphore(policy.limits.max_concurrency)

    def post(
        self,
        spec: ProviderSpec,
        credentials: Credentials,
        path: str,
        body: dict,
        budget: CallBudget,
    ) -> TransportResponse:
        # The internal ID is ours; it never fills a missing upstream request-ID field.
        correlation_id = uuid4().hex
        with protected_trace_scope():
            diagnostic("started", correlation_id, spec.adapter)
            try:
                result = self._post(spec, credentials, path, body, budget)
            except ProviderError as error:
                diagnostic("failed", correlation_id, spec.adapter, error.code)
                if isinstance(error, ProviderResponseError):
                    raise
                raise ProviderResponseError(error.code, error.retryable, error.usage) from None
            diagnostic("completed", correlation_id, spec.adapter)
            return result

    def _post(
        self,
        spec: ProviderSpec,
        credentials: Credentials,
        path: str,
        body: dict,
        budget: CallBudget,
    ) -> TransportResponse:
        validate_context(self.context)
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
        from .contracts import private_endpoint

        return self._exchange(
            spec.base_url,
            headers,
            data,
            deadline,
            method="POST",
            path=path,
            credentials=credentials,
            endpoint=private_endpoint(spec.base_url, spec.purpose, (self.policy,)),
        )

    def chat(self, spec, credentials, messages, *, max_output_tokens=1024):
        """Bounded plain conversation; separate from structured AI/RAG execution."""
        data, headers = self._chat_request(spec, credentials, messages, max_output_tokens, False)
        with protected_trace_scope():
            result = self._exchange(
                spec.base_url,
                headers,
                data,
                Deadline(time.monotonic() + 45),
                method="POST",
                path="chat/completions",
                credentials=credentials,
            )
        choices = result.body.get("choices")
        if not isinstance(choices, list) or len(choices) != 1 or not isinstance(choices[0], dict):
            raise ProviderError("provider_invalid_structure")
        message = choices[0].get("message")
        text = (
            message.get("content")
            if isinstance(message, dict) and message.get("role") == "assistant"
            else None
        )
        if (
            not isinstance(text, str)
            or not text.strip()
            or len(text) > 20000
            or message.get("tool_calls")
        ):
            raise ProviderError("provider_invalid_structure")
        if any(
            s and s.get_secret_value() in text for s in (credentials.bearer, credentials.vendor)
        ):
            raise ProviderError("provider_invalid_structure")
        return text.strip()

    def stream_chat(self, spec, credentials, messages, *, max_output_tokens=1024):
        from .chat_stream import stream_chat

        # A generator may resume on different worker threads. Keep trace-scope
        # tokens local to each next/close, never across a yield.
        source = stream_chat(self, spec, credentials, messages, max_output_tokens)
        try:
            while True:
                with protected_trace_scope():
                    try:
                        part = next(source)
                    except StopIteration:
                        return
                yield part
        finally:
            with protected_trace_scope():
                source.close()

    def _chat_request(self, spec, credentials, messages, max_output_tokens, streaming):
        validate_context(self.context)
        if (
            spec.security_ref != self.policy.ref
            or spec.base_url not in self.policy.allowed_base_urls
            or spec.adapter != "OPENAI_CHAT_COMPLETIONS_V1"
            or spec.profile != "STANDARD_V1"
            or spec.purpose != "GENERATION"
            or not 1 <= max_output_tokens <= 2048
        ):
            raise ProviderError("provider_policy_mismatch")
        body = {
            "model": spec.model,
            "messages": messages,
            "stream": streaming,
            "store": False,
            spec.chat_token_parameter: max_output_tokens,
        }
        data = encode_json(body, self.policy.limits)
        headers = [
            (b"Content-Type", b"application/json"),
            (b"Accept", b"text/event-stream" if streaming else b"application/json"),
            (b"Accept-Encoding", b"identity"),
            (b"Connection", b"close"),
            (b"Host", urlsplit(spec.base_url).hostname.encode("ascii")),
            (b"Content-Length", str(len(data)).encode("ascii")),
            *credentials.headers(spec),
        ]
        return data, headers

    def models(self, base_url: str, bearer: SecretStr) -> list[str]:
        """Read only /models; not inference, capability evidence or provider activation."""
        from .urls import canonical_url

        validate_context(self.context)
        base_url = canonical_url(base_url)
        if base_url not in self.policy.allowed_base_urls:
            raise ProviderError("provider_policy_mismatch")
        raw = bearer.get_secret_value()
        if not raw or len(raw) > 8192 or any(ord(c) < 33 or ord(c) > 126 for c in raw):
            raise ProviderError("invalid_credentials")
        headers = [
            (b"Accept", b"application/json"),
            (b"Accept-Encoding", b"identity"),
            (b"Connection", b"close"),
            (b"Host", urlsplit(base_url).hostname.encode("ascii")),
            (b"Authorization", b"Bearer " + raw.encode("ascii")),
        ]
        with protected_trace_scope():
            response = self._exchange(
                base_url,
                headers,
                b"",
                Deadline(time.monotonic() + 15),
                method="GET",
                path="models",
            )
        items = response.body.get("data")
        if not isinstance(items, list) or len(items) > 2000:
            raise ProviderError("provider_invalid_structure")
        # Never forward provider metadata, errors or reflected keys to the browser.
        return sorted(
            {
                item["id"]
                for item in items
                if isinstance(item, dict)
                and isinstance(item.get("id"), str)
                and len(item["id"]) <= 200
                and re.fullmatch(MODEL_ID_PATTERN, item["id"])
                and raw not in item["id"]
            },
            key=str.casefold,
        )

    def _exchange(
        self, base_url, headers, data, deadline, *, method, path, credentials=None, endpoint=None
    ):
        limits = self.policy.limits
        if sum(len(k) + len(v) + 4 for k, v in headers) > limits.max_header_bytes:
            raise ProviderError("provider_headers_too_large")
        if not self.slots.acquire(timeout=deadline.left(limits.pool_seconds)):
            raise ProviderError("provider_busy", True)
        provider_request_id = None
        try:
            backend = PinnedBackend(
                urlsplit(base_url).hostname,
                self.resolver,
                deadline,
                limits,
                self.policy.denied_networks,
                endpoint,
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
                    method,
                    base_url + "/" + path,
                    headers=headers,
                    content=data,
                    extensions={"timeout": timeouts},
                ) as response:
                    if (
                        sum(len(k) + len(v) + 4 for k, v in response.headers)
                        > limits.max_header_bytes
                    ):
                        raise ProviderError("provider_headers_too_large")
                    provider_request_id = (
                        _provider_request_id(response.headers, credentials) if credentials else None
                    )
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
                    return TransportResponse(value, provider_request_id)
        except ProviderError as error:
            raise ProviderResponseError(
                error.code, error.retryable, error.usage, request_id=provider_request_id
            ) from None
        except (httpcore.TimeoutException, TimeoutError):
            raise ProviderResponseError(
                "provider_timeout", True, request_id=provider_request_id
            ) from None
        except (httpcore.RemoteProtocolError, httpcore.LocalProtocolError):
            raise ProviderResponseError(
                "provider_protocol", request_id=provider_request_id
            ) from None
        except (httpcore.NetworkError, OSError):
            raise ProviderResponseError(
                "provider_connection", True, request_id=provider_request_id
            ) from None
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
