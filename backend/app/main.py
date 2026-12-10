from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app import __version__
from app.agents.provider import OpenAIProvider
from app.agents.service import AIService
from app.api.v1.router import router as v1_router
from app.assessment.repository import AssessmentRepository
from app.assessment.service import AssessmentService
from app.content.authoring_repository import ContentRepository
from app.content.repository import CareerRepository
from app.core.database import IdentityDatabase, ModuleDatabase
from app.core.settings import Settings, get_settings
from app.identity.repository import PostgresAccountRepository
from app.identity.token_verifier import SupabaseTokenVerifier
from app.learning.practice import PracticeService
from app.learning.service import LearningService
from app.operations.router import router as health_router
from app.questions.repository import QuestionRepository
from app.rag.service import RAGService
from app.rag.storage import R2Storage


def create_app(settings: Settings | None = None) -> FastAPI:
    config = settings if settings is not None else get_settings()
    database = (
        IdentityDatabase(config.database_url.get_secret_value())
        if config.database_url.get_secret_value()
        else None
    )
    learning_database = (
        ModuleDatabase(config.learning_database_url.get_secret_value(), role="tn_learning")
        if config.learning_database_url.get_secret_value()
        else None
    )
    content_database = (
        ModuleDatabase(config.content_database_url.get_secret_value(), role="tn_content")
        if config.content_database_url.get_secret_value()
        else None
    )

    assessment_database = (
        ModuleDatabase(config.assessment_database_url.get_secret_value(), role="tn_assessment")
        if config.assessment_database_url.get_secret_value()
        else None
    )

    agents_database = (
        ModuleDatabase(config.agents_database_url.get_secret_value(), role="tn_agents")
        if config.agents_database_url.get_secret_value()
        else None
    )
    rag_database = (
        ModuleDatabase(config.rag_database_url.get_secret_value(), role="tn_rag")
        if config.rag_database_url.get_secret_value()
        else None
    )
    provider = (
        OpenAIProvider(config.openai_api_key.get_secret_value())
        if config.openai_api_key.get_secret_value()
        else None
    )
    storage = (
        R2Storage(
            endpoint=config.r2_endpoint,
            bucket=config.r2_bucket,
            access_key=config.r2_access_key.get_secret_value(),
            secret_key=config.r2_secret_key.get_secret_value(),
        )
        if config.r2_endpoint
        and config.r2_bucket
        and config.r2_access_key.get_secret_value()
        and config.r2_secret_key.get_secret_value()
        else None
    )

    @asynccontextmanager
    async def lifespan(application: FastAPI):
        if agents_database is not None:
            agents_database.open()
        if rag_database is not None:
            rag_database.open()
        if database is not None:
            database.open()
        if learning_database is not None:
            learning_database.open()
        if content_database is not None:
            content_database.open()
        if assessment_database is not None:
            assessment_database.open()
        try:
            yield
        finally:
            if agents_database is not None:
                agents_database.close()
            if rag_database is not None:
                rag_database.close()
            if assessment_database is not None:
                assessment_database.close()
            if database is not None:
                database.close()
            if learning_database is not None:
                learning_database.close()
            if content_database is not None:
                content_database.close()

    application = FastAPI(title=config.app_name, version=__version__, lifespan=lifespan)
    application.state.ai_service = AIService(agents_database, provider) if agents_database else None
    application.state.learning_service = (
        LearningService(learning_database, application.state.ai_service)
        if learning_database
        else None
    )
    if application.state.learning_service:
        application.state.learning_service.practice = PracticeService(
            application.state.learning_service
        )
    application.state.rag_service = (
        RAGService(rag_database, provider, storage)
        if rag_database and provider and storage
        else None
    )
    application.state.assessment_service = (
        AssessmentService(AssessmentRepository(assessment_database))
        if assessment_database
        else None
    )
    application.state.account_repository = (
        PostgresAccountRepository(database) if database is not None else None
    )
    application.state.career_repository = (
        CareerRepository(learning_database) if learning_database is not None else None
    )
    application.state.content_repository = (
        ContentRepository(content_database) if content_database is not None else None
    )
    application.state.question_repository = (
        QuestionRepository(content_database) if content_database is not None else None
    )
    application.state.token_verifier = (
        SupabaseTokenVerifier(config.supabase_url) if config.supabase_url else None
    )
    application.add_middleware(
        CORSMiddleware,
        allow_origins=config.cors_origins,
        allow_credentials=False,
        allow_methods=["GET", "POST", "PATCH", "PUT", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type", "Idempotency-Key"],
    )
    application.include_router(health_router)
    application.include_router(v1_router)
    return application


app = create_app()
