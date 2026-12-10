from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app import __version__
from app.api.v1.router import router as v1_router
from app.assessment.repository import AssessmentRepository
from app.assessment.service import AssessmentService
from app.content.authoring_repository import ContentRepository
from app.content.repository import CareerRepository
from app.core.database import IdentityDatabase, ModuleDatabase
from app.core.settings import Settings, get_settings
from app.identity.repository import PostgresAccountRepository
from app.identity.token_verifier import SupabaseTokenVerifier
from app.operations.router import router as health_router
from app.questions.repository import QuestionRepository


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

    @asynccontextmanager
    async def lifespan(application: FastAPI):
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
            if assessment_database is not None:
                assessment_database.close()
            if database is not None:
                database.close()
            if learning_database is not None:
                learning_database.close()
            if content_database is not None:
                content_database.close()

    application = FastAPI(title=config.app_name, version=__version__, lifespan=lifespan)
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
