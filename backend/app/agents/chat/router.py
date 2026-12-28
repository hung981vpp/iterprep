from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Header, Request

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
