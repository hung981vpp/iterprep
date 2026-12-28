"""Real HTTPCore framing over synthetic pinned I/O; never a paid provider call."""

import json

import pytest

from app.agents.provider import ProviderError
from app.agents.provider_transport import transport
from app.agents.provider_transport.chat_stream import events
from app.agents.provider_transport.transport import SecureTransport

from .fixtures import credentials, limits, policy, spec
from .test_transport import Backend, Stream


def frame(content=None, *, reason=None, **extra):
    delta = {"role": "assistant", **extra}
    if content is not None:
        delta["content"] = content
    return (
        "data: "
        + json.dumps(
            {"choices": [{"index": 0, "delta": delta, "finish_reason": reason}]}, ensure_ascii=False
        )
        + "\r\n\r\n"
    ).encode()


def setup(monkeypatch, body, *, headers=b"", chunks=None):
    head = (
        b"HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\n"
        + headers
        + f"Content-Length: {len(body)}\r\n\r\n".encode()
    )

    class SplitStream(Stream):
        def __init__(self):
            super().__init__(head + body)
            self.parts = iter(chunks or [head + body])
            self.reads, self.closed = 0, False

        def read(self, max_bytes, timeout=None):
            self.reads += 1
            return next(self.parts, b"")

        def close(self):
            self.closed = True

    stream = SplitStream()
    if chunks:
        stream.parts = iter([head + chunks[0], *chunks[1:]])
    monkeypatch.setattr(transport, "PinnedBackend", lambda *a: Backend(stream))
    s = spec("OPENAI_CHAT_COMPLETIONS_V1")
    source = SecureTransport(policy(s)).stream_chat(
        s, credentials(s), [{"role": "user", "content": "Synthetic"}]
    )
    return source, stream


def test_first_delta_is_available_before_remainder_is_read_and_close_releases(monkeypatch):
    first, rest = frame("Xin chào "), frame("bạn", reason="stop") + b"data: [DONE]\r\n\r\n"
    source, stream = setup(monkeypatch, first + rest, chunks=[first, rest])
    assert next(source) == "Xin chào " and stream.reads == 1
    assert not stream.closed
    assert list(source) == ["bạn"] and stream.closed
    payload = json.loads(b"".join(stream.sent).split(b"\r\n\r\n", 1)[1])
    assert payload["stream"] is True and payload["store"] is False
    assert payload["max_completion_tokens"] == 1024 and "tools" not in payload


def test_cancel_closes_pinned_connection(monkeypatch):
    source, stream = setup(
        monkeypatch, frame("Synthetic answer") + frame(reason="stop") + b"data: [DONE]\n\n"
    )
    assert next(source) == "Synthetic answer"
    source.close()
    assert stream.closed


def test_clean_eof_after_explicit_finish_is_valid_without_done_sentinel(monkeypatch):
    source, stream = setup(monkeypatch, frame("Public answer") + frame(reason="stop"))
    assert list(source) == ["Public answer"] and stream.closed


def test_utf8_and_sse_delimiters_can_be_split_at_every_byte():
    raw = 'data: {"text":"Chào bạn"}\r\n\r\ndata: [DONE]\n\n'.encode()
    assert list(events((bytes([b]) for b in raw), limits())) == ['{"text":"Chào bạn"}', "[DONE]"]


@pytest.mark.parametrize(
    "body",
    [
        frame("unfinished"),
        frame(reason="stop") + b"data: [DONE]\n\n",
        b"data: invalid-json\n\n",
        frame("text", tool_calls=[{"id": "tool"}]),
        frame("text", reason="tool_calls"),
        frame("text", reason="stop") + b"data: [DONE]",
        frame("SYNTHETIC-") + frame("canary-token", reason="stop") + b"data: [DONE]\n\n",
    ],
)
def test_malformed_truncated_tools_and_split_secret_are_rejected(monkeypatch, body):
    source, stream = setup(monkeypatch, body)
    visible = []
    with pytest.raises(ProviderError):
        for delta in source:
            visible.append(delta)
    assert "SYNTHETIC-canary-token" not in "".join(visible) and stream.closed


def test_reasoning_is_never_forwarded(monkeypatch):
    source, _ = setup(
        monkeypatch,
        frame(reasoning_content="SYNTHETIC private")
        + frame("Public", reason="stop")
        + b"data: [DONE]\n\n",
    )
    assert list(source) == ["Public"]


@pytest.mark.parametrize(
    "headers", [b"Content-Encoding: gzip\r\n", b"Content-Type: text/event-stream\r\n"]
)
def test_ambiguous_or_compressed_headers_are_rejected(monkeypatch, headers):
    source, stream = setup(
        monkeypatch, frame("answer", reason="stop") + b"data: [DONE]\n\n", headers=headers
    )
    with pytest.raises(ProviderError):
        list(source)
    assert stream.closed
