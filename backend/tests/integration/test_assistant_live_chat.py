"""Actual SQL/crypto/session guards; synthetic transport only, no inference cost."""

from types import SimpleNamespace
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from pg_support import Bridge, Database
from test_saved_connection_check import f as saved_provider_fixture

from app.agents.chat.service import ChatBody, ChatService
from app.agents.provider import ProviderError
from app.agents.provider_configuration.crypto import ControlError
from app.core.settings import Settings
from app.main import create_app


@pytest.fixture(scope="module")
def bridge():
    db = Bridge()
    db.execute("revoke usage on schema auth from tn_provider_runtime_owner")
    yield db
    db.close()


@pytest.fixture
def f(bridge, tmp_path):
    return saved_provider_fixture.__wrapped__(bridge, tmp_path)


def chat(f):
    s = ChatService(
        Database(f.db, "tn_agents"), f.environment, f.keys, f.trust, f.identity, enabled=True
    )
    calls = []

    class Transport:
        def __init__(self, policy):
            self.policy = policy

        def chat(self, spec, credentials, messages, **limits):
            assert messages[0]["role"] == "system" and messages[-1]["role"] == "user"
            assert spec.model == f.model and limits["max_output_tokens"] == 1024
            calls.append(True)
            return "SYNTHETIC reply, no measured result."

        def stream_chat(self, spec, credentials, messages, **limits):
            text = self.chat(spec, credentials, messages, **limits)
            yield text[:10]
            yield text[10:]

    s.transport = Transport
    return s, calls


def body(text="SYNTHETIC user message"):
    return ChatBody.model_validate({"messages": [{"role": "user", "content": text}]})


def test_stream_deltas_precede_receipt_completion_and_replay_never_reissues(f):
    service, calls = chat(f)
    session, key = uuid4(), uuid4()
    source = service.stream_reply(f.admin, session, key, body())
    first = next(source)
    assert first["type"] == "delta" and len(calls) == 1
    assert (
        f.db.scalar("select status id from app_private.assistant_chat_requests where id=%s", (key,))
        == "RUNNING"
    )
    remaining = list(source)
    assert remaining[-1]["type"] == "done" and remaining[-1]["status"] == "SUCCEEDED"
    assert first["text"] + remaining[0]["text"] == remaining[-1]["reply"]
    replay = list(service.stream_reply(f.admin, session, key, body()))
    assert len(replay) == 1 and replay[0] == remaining[-1] and len(calls) == 1


def test_stream_close_fails_receipt_and_releases_concurrency(f):
    service, calls = chat(f)
    session, key = uuid4(), uuid4()
    source = service.stream_reply(f.admin, session, key, body())
    assert next(source)["type"] == "delta"
    source.close()
    replay = list(service.stream_reply(f.admin, session, key, body()))
    assert replay[0]["status"] == "FAILED" and len(calls) == 1
    assert replay[0]["error_code"] == "chat_interrupted"
    assert service.slots.acquire(blocking=False)
    service.slots.release()


def test_stream_rechecks_account_before_success_and_sanitizes_error(f):
    service, calls = chat(f)
    source = service.stream_reply(f.admin, uuid4(), uuid4(), body())
    assert next(source)["type"] == "delta"
    f.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (f.admin,))
    result = list(source)
    assert result[-1]["type"] == "error" and result[-1]["code"] == "forbidden"
    assert not any(e["type"] == "done" for e in result) and len(calls) == 1


def test_stream_http_is_authenticated_sse_and_does_not_buffer_the_result(f):
    import json

    service, calls = chat(f)
    app = create_app(Settings(_env_file=None))
    app.state.chat_service = service
    app.state.token_verifier = SimpleNamespace(
        verify=lambda _: SimpleNamespace(user_id=f.admin, session_id=uuid4())
    )
    with TestClient(app) as client:
        path = "/v1/assistant/chat/stream"
        assert client.post(path, json=body().model_dump()).status_code == 401
        response = client.post(
            path,
            headers={"Authorization": "Bearer synthetic", "Idempotency-Key": str(uuid4())},
            json=body().model_dump(),
        )
        assert response.status_code == 200 and response.headers["content-type"].startswith(
            "text/event-stream"
        )
        assert (
            response.headers["cache-control"] == "no-store"
            and response.headers["x-accel-buffering"] == "no"
        )
        frames = [
            json.loads(line[6:]) for line in response.text.splitlines() if line.startswith("data: ")
        ]
        assert [e["type"] for e in frames] == ["delta", "delta", "done"] and len(calls) == 1


def test_asgi_disconnect_closes_stream_and_never_retries_provider(f):
    import asyncio

    from starlette.requests import ClientDisconnect

    from app.agents.chat.router import stream_chat

    service, calls = chat(f)
    session, key = uuid4(), uuid4()

    async def run():
        request = SimpleNamespace(app=SimpleNamespace(state=SimpleNamespace(chat_service=service)))
        response = await stream_chat(
            body(), SimpleNamespace(user_id=f.admin, session_id=session), request, key
        )

        async def send(message):
            if message["type"] == "http.response.body":
                raise OSError("SYNTHETIC disconnected client")

        with pytest.raises(ClientDisconnect):
            await response({"type": "http", "asgi": {"spec_version": "2.4"}}, None, send)

    asyncio.run(run())
    assert len(calls) == 1
    replay = list(service.stream_reply(f.admin, session, key, body()))
    assert replay[0]["status"] == "FAILED" and replay[0]["error_code"] == "chat_interrupted"


def test_unexpected_stream_error_has_no_raw_diagnostics(f):
    service, _ = chat(f)

    class Failure:
        def __init__(self, policy):
            pass

        def stream_chat(self, *a, **kw):
            raise RuntimeError("SYNTHETIC_SECRET_DIAGNOSTIC")
            yield  # pragma: no cover

    service.transport = Failure
    result = list(service.stream_reply(f.admin, uuid4(), uuid4(), body()))
    assert result[-1]["type"] == "error"
    assert result[-1]["code"] == "chat_provider_unavailable"
    assert "SYNTHETIC_SECRET_DIAGNOSTIC" not in str(result)


def test_chat_reply_and_idempotent_replay_are_not_assessment_or_activation(f):
    service, calls = chat(f)
    session, key = uuid4(), uuid4()
    before = [
        f.db.scalar(f"select count(*) id from app_private.{t}")
        for t in ("skill_results", "ai_runs", "ai_runtime_calls", "operation_configs")
    ]
    result = service.reply(f.admin, session, key, body())
    assert result["status"] == "SUCCEEDED" and result["reply"].startswith("SYNTHETIC reply")
    assert service.reply(f.admin, session, key, body()) == result and len(calls) == 1
    assert before == [
        f.db.scalar(f"select count(*) id from app_private.{t}")
        for t in ("skill_results", "ai_runs", "ai_runtime_calls", "operation_configs")
    ]
    with pytest.raises(ControlError, match="chat_request_conflict"):
        service.reply(f.admin, session, key, body("Different synthetic input"))
    with pytest.raises(ControlError, match="forbidden"):
        service.reply(f.admin, uuid4(), key, body())
    assert len(calls) == 1


def test_failure_is_terminal_and_does_not_automatically_call_again(f):
    service, calls = chat(f)

    class Failure:
        def __init__(self, policy):
            pass

        def chat(self, *a, **k):
            calls.append(True)
            raise ProviderError("provider_timeout")

    service.transport = Failure
    session, key = uuid4(), uuid4()
    with pytest.raises(ControlError, match="provider_timeout"):
        service.reply(f.admin, session, key, body())
    assert service.reply(f.admin, session, key, body())["status"] == "FAILED"
    assert len(calls) == 1


def test_expired_receipt_cannot_be_finalized_or_reissued(f):
    from app.agents.provider_configuration.crypto import sha

    service, calls = chat(f)
    session, key = uuid4(), uuid4()
    service.command(f.admin, session, "START", id=str(key), request_hash=sha(body().model_dump()))
    f.db.execute(
        "update app_private.assistant_chat_requests "
        "set deadline_at=clock_timestamp()-interval '1 second' where id=%s",
        (key,),
    )
    result = service.command(
        f.admin, session, "FINISH", id=str(key), status="SUCCEEDED", reply="SYNTHETIC late answer"
    )
    assert result["request"]["status"] == "FAILED" and result["request"]["reply"] is None
    assert service.reply(f.admin, session, key, body())["status"] == "FAILED"
    assert calls == []


def test_rate_and_active_user_guards(f):
    service, calls = chat(f)
    session = uuid4()
    for _ in range(6):
        service.reply(f.admin, session, uuid4(), body())
    with pytest.raises(ControlError, match="chat_rate_limited"):
        service.reply(f.admin, session, uuid4(), body())
    assert len(calls) == 6
    f.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (f.admin,))
    with pytest.raises(ControlError, match="forbidden"):
        service.reply(f.admin, session, uuid4(), body())


def test_chat_http_auth_body_sanitization_and_safe_reply(f):
    service, calls = chat(f)
    app = create_app(Settings(_env_file=None))
    app.state.chat_service = service
    principal = SimpleNamespace(user_id=f.admin, session_id=uuid4())
    app.state.token_verifier = SimpleNamespace(verify=lambda _: principal)
    with TestClient(app) as client:
        path = "/v1/assistant/chat"
        headers = {"Authorization": "Bearer synthetic", "Idempotency-Key": str(uuid4())}
        assert client.post(path, json={"messages": []}).status_code == 401
        bad = client.post(
            path,
            headers=headers,
            json={"messages": [{"role": "system", "content": "SYNTHETIC_SECRET"}]},
        )
        assert bad.status_code == 422 and "SYNTHETIC_SECRET" not in bad.text
        response = client.post(path, headers=headers, json=body().model_dump())
        assert response.status_code == 200 and response.headers["cache-control"] == "no-store"
        assert set(response.json()) == {"request_id", "status", "reply", "error_code"}
        assert "credential" not in response.text and len(calls) == 1
    for role in ("anon", "authenticated", "service_role", "tn_operations"):
        assert not f.db.scalar(
            "select has_function_privilege(%s,"
            "'app_private.assistant_chat(text,jsonb)','EXECUTE') id",
            (role,),
        )
