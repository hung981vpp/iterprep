from fastapi import APIRouter

from app.agents.chat.router import router as chat_router
from app.agents.provider_configuration.router import router as provider_configuration_router
from app.agents.router import router as ai_router
from app.assessment.router import router as assessment_router
from app.content.authoring_router import router as content_router
from app.content.router import router as career_router
from app.identity.router import router as identity_router
from app.learning.router import router as learning_router
from app.operations.console import router as console_router
from app.questions.router import router as question_router
from app.rag.indexes.router import router as index_router
from app.rag.router import router as rag_router

# No placeholder business endpoint returns a successful measurement or AI result.
router = APIRouter(prefix="/v1")
router.include_router(chat_router)
router.include_router(identity_router)
router.include_router(career_router)
router.include_router(content_router)

router.include_router(question_router)

router.include_router(assessment_router)

router.include_router(ai_router)
router.include_router(rag_router)

router.include_router(learning_router)

router.include_router(provider_configuration_router)

router.include_router(index_router)

router.include_router(console_router)
