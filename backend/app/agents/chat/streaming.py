"""Public content deltas; final receipts use the same idempotency boundary."""

import time
from contextlib import closing

from app.agents.provider import ProviderError
from app.agents.provider_configuration.crypto import ControlError, sha

from .service import SYSTEM


def stream_reply(service, user, session, request_id, body):
    identity = str(request_id)
    if not service.slots.acquire(blocking=False):
        yield {"type": "error", "request_id": identity, "code": "chat_busy"}
        return
    started, settled = False, False
    try:
        context = service.command(user, session, "CONTEXT")
        spec, credentials, policy = service.resolve(context)
        begun = service.command(
            user, session, "START", id=identity, request_hash=sha(body.model_dump())
        )
        if not begun["new"]:
            yield {"type": "done", **service.result(begun["request"])}
            return
        started = True
        messages = [{"role": "system", "content": SYSTEM}, *[m.model_dump() for m in body.messages]]

        def verify_current():
            latest = service.command(user, session, "CONTEXT")
            service.resolve(latest)
            if (
                latest["security_id"] != context["security_id"]
                or latest["provider"]["config_sha256"] != context["provider"]["config_sha256"]
            ):
                raise ControlError("chat_configuration_changed")

        text, checked = "", time.monotonic()
        with closing(
            service.transport(policy).stream_chat(
                spec,
                credentials,
                messages,
                max_output_tokens=1024,
            )
        ) as source:
            for delta in source:
                if time.monotonic() - checked >= 1:
                    verify_current()
                    checked = time.monotonic()
                text += delta
                if len(text) > 20000:
                    raise ProviderError("provider_invalid_structure")
                yield {"type": "delta", "request_id": identity, "text": delta}
        verify_current()
        if not text.strip():
            raise ProviderError("provider_invalid_structure")
        result = service.result(
            service.command(user, session, "FINISH", id=identity, status="SUCCEEDED", reply=text)[
                "request"
            ]
        )
        settled = True
        yield {"type": "done", **result}
    except Exception as error:
        safe = {
            "provider_timeout",
            "provider_invalid_structure",
            "chat_configuration_changed",
            "chat_rate_limited",
            "chat_request_conflict",
            "chat_unavailable",
            "forbidden",
        }
        code = getattr(error, "code", None)
        code = code if code in safe else "chat_provider_unavailable"
        if started:
            try:
                service.command(
                    user, session, "FINISH", id=identity, status="FAILED", error_code=code
                )
                settled = True
            except ControlError:
                pass
        yield {"type": "error", "request_id": identity, "code": code}
    finally:
        try:
            if started and not settled:
                try:
                    service.command(
                        user,
                        session,
                        "FINISH",
                        id=identity,
                        status="FAILED",
                        error_code="chat_interrupted",
                    )
                except ControlError:
                    pass
        finally:
            service.slots.release()
