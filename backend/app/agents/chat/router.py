import json
from typing import Annotated
from uuid import UUID

import anyio
from fastapi import APIRouter, Header, Request
from fastapi.responses import StreamingResponse
from starlette.concurrency import iterate_in_threadpool, run_in_threadpool

from app.agents.provider_configuration.router import SensitiveRoute
from app.identity.dependencies import CurrentUser

from .service import ChatBody, ChatReply

router = APIRouter(prefix="/assistant", tags=["Assistant chat"], route_class=SensitiveRoute)


@router.post("/chat", response_model=ChatReply)
def chat(
    body: ChatBody,
    user: CurrentUser,
    request: Request,
    key: Annotated[UUID, Header(alias="Idempotency-Key")],
):
    return request.app.state.chat_service.reply(user.user_id, user.session_id, key, body)


class ChatStreamResponse(StreamingResponse):
    media_type = "text/event-stream"

    async def __call__(self, scope, receive, send):
        try:
            await super().__call__(scope, receive, send)
        finally:
            # Ensure a disconnect closes the provider iterator and receipt, too.
            with anyio.CancelScope(shield=True):
                await self.body_iterator.aclose()


@router.post("/chat/stream", response_class=ChatStreamResponse)
async def stream_chat(
    body: ChatBody,
    user: CurrentUser,
    request: Request,
    key: Annotated[UUID, Header(alias="Idempotency-Key")],
):
    source = request.app.state.chat_service.stream_reply(user.user_id, user.session_id, key, body)

    async def events():
        try:
            async for event in iterate_in_threadpool(source):
                yield "data: " + json.dumps(event, ensure_ascii=False) + "\n\n"
        finally:
            with anyio.CancelScope(shield=True):
                await run_in_threadpool(source.close)

    return ChatStreamResponse(
        events(), headers={"Cache-Control": "no-store", "X-Accel-Buffering": "no"}
    )
