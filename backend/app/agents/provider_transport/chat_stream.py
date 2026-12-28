"""Bounded OpenAI-compatible SSE over the existing pinned network backend."""

import codecs
import time
from urllib.parse import urlsplit

import httpcore

from app.agents.provider import ProviderError

from . import transport as wire
from .network import Deadline


def events(chunks, limits):
    decoder = codecs.getincrementaldecoder("utf-8")("strict")
    line, data, size, count, cr = "", [], 0, 0, False
    try:
        for chunk in chunks:
            size += len(chunk)
            if size > limits.max_response_bytes:
                raise ProviderError("provider_response_too_large")
            for ch in decoder.decode(chunk):
                if ch == "\n" and cr:
                    cr = False
                    continue
                cr = ch == "\r"
                if ch not in "\r\n":
                    line += ch
                    if len(line) + sum(map(len, data)) > 65536:
                        raise ProviderError("provider_response_too_large")
                    continue
                if not line:
                    if data:
                        count += 1
                        if count > 4096:
                            raise ProviderError("provider_response_too_large")
                        yield "\n".join(data)
                        data = []
                elif line.startswith("data:"):
                    data.append(line[5:].removeprefix(" "))
                line = ""
        decoder.decode(b"", final=True)
    except UnicodeError:
        raise ProviderError("provider_invalid_structure") from None
    if line or data:
        raise ProviderError("provider_invalid_structure")


class SecretFilter:
    """Hold only a possible secret prefix, including across provider frames."""

    def __init__(self, credentials):
        self.secrets = [s.get_secret_value() for s in (credentials.bearer, credentials.vendor) if s]
        self.pending = ""

    def push(self, text):
        value = self.pending + text
        if any(secret in value for secret in self.secrets):
            raise ProviderError("provider_invalid_structure")
        hold = max(
            (
                n
                for s in self.secrets
                for n in range(1, min(len(s), len(value)) + 1)
                if value.endswith(s[:n])
            ),
            default=0,
        )
        self.pending = value[-hold:] if hold else ""
        return value[:-hold] if hold else value


def stream_chat(client, spec, credentials, messages, max_output_tokens):
    data, headers = client._chat_request(spec, credentials, messages, max_output_tokens, True)
    limits = client.policy.limits
    deadline = Deadline(time.monotonic() + 45)
    if sum(len(k) + len(v) + 4 for k, v in headers) > limits.max_header_bytes:
        raise ProviderError("provider_headers_too_large")
    if not client.slots.acquire(timeout=deadline.left(limits.pool_seconds)):
        raise ProviderError("provider_busy", True)
    try:
        backend = wire.PinnedBackend(
            urlsplit(spec.base_url).hostname,
            client.resolver,
            deadline,
            limits,
            client.policy.denied_networks,
            None,
        )
        with httpcore.ConnectionPool(
            ssl_context=client.context,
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
                spec.base_url + "/chat/completions",
                headers=headers,
                content=data,
                extensions={"timeout": timeouts},
            ) as response:
                if sum(len(k) + len(v) + 4 for k, v in response.headers) > limits.max_header_bytes:
                    raise ProviderError("provider_headers_too_large")
                if response.status != 200:
                    if 300 <= response.status < 400:
                        raise ProviderError("provider_redirect")
                    client._error(response.status, {})
                head = {}
                for k, v in response.headers:
                    name = k.lower()
                    if name in (b"content-type", b"content-encoding", b"content-length"):
                        if name in head:
                            raise ProviderError("provider_protocol")
                        head[name] = v.lower()
                if head.get(b"content-encoding", b"identity") != b"identity":
                    raise ProviderError("provider_compressed_response")
                if head.get(b"content-type", b"").split(b";", 1)[0].strip() != b"text/event-stream":
                    raise ProviderError("provider_content_type")
                length = head.get(b"content-length")
                if length is not None and (
                    not length.isdigit() or int(length) > limits.max_response_bytes
                ):
                    raise ProviderError("provider_response_too_large")
                guard, full, finished = SecretFilter(credentials), "", False
                for raw in events(response.iter_stream(), limits):
                    deadline.left(limits.read_seconds)
                    if raw == "[DONE]":
                        if not finished or not full.strip():
                            raise ProviderError("provider_invalid_structure")
                        if guard.pending:
                            yield guard.pending
                        return
                    value = wire.decode_json(raw.encode(), limits)
                    choices = value.get("choices") if isinstance(value, dict) else None
                    if choices == []:  # Optional usage-only chunk, never forwarded.
                        continue
                    if (
                        not isinstance(choices, list)
                        or len(choices) != 1
                        or not isinstance(choices[0], dict)
                    ):
                        raise ProviderError("provider_invalid_structure")
                    choice = choices[0]
                    delta = choice.get("delta")
                    if (
                        choice.get("index") != 0
                        or not isinstance(delta, dict)
                        or delta.get("role", "assistant") != "assistant"
                        or delta.get("tool_calls")
                        or delta.get("function_call")
                    ):
                        raise ProviderError("provider_invalid_structure")
                    text = delta.get("content")
                    if text is not None and not isinstance(text, str):
                        raise ProviderError("provider_invalid_structure")
                    if text:
                        if finished or len(full) + len(text) > 20000:
                            raise ProviderError("provider_invalid_structure")
                        full += text
                        public = guard.push(text)
                        if public:
                            yield public
                    reason = choice.get("finish_reason")
                    if reason is not None:
                        if finished or reason not in ("stop", "length"):
                            raise ProviderError("provider_invalid_structure")
                        finished = True
                # Some compatible gateways end cleanly after finish_reason
                # instead of sending a separate [DONE] sentinel.
                if not finished or not full.strip():
                    raise ProviderError("provider_invalid_structure")
                if guard.pending:
                    yield guard.pending
    except ProviderError:
        raise
    except (httpcore.TimeoutException, TimeoutError):
        raise ProviderError("provider_timeout", True) from None
    except (httpcore.RemoteProtocolError, httpcore.LocalProtocolError):
        raise ProviderError("provider_protocol") from None
    except (httpcore.NetworkError, OSError):
        raise ProviderError("provider_connection", True) from None
    finally:
        client.slots.release()
