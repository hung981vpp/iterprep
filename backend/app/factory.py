from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app import __version__
from app.agents.chat.service import ChatService
from app.agents.provider import OpenAIProvider
from app.agents.provider_configuration.crypto import Keyrings
from app.agents.provider_configuration.policies import PolicyTrust
from app.agents.provider_configuration.service import ConfigurationService
from app.agents.provider_runtime.resolver import ProviderResolver
from app.agents.service import AIService
from app.api.v1.router import router as v1_router
from app.assessment.exploratory import ExploratoryService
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
from app.operations.console import ConsoleRepository
from app.operations.router import router as health_router
from app.questions.repository import QuestionRepository
from app.rag.indexes.runtime import ManagedAdmission
from app.rag.indexes.service import IndexService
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
    operations_database = (
        ModuleDatabase(config.operations_database_url.get_secret_value(), role="tn_operations")
        if config.operations_database_url.get_secret_value()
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
        if operations_database is not None:
            operations_database.open()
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
            if operations_database is not None:
                operations_database.close()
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
    application.state.chat_service = ChatService(
        agents_database,
        config.ai_configuration_environment,
        Keyrings(config.ai_keyring_directory),
        PolicyTrust(config.ai_policy_trust_directory, config.ai_configuration_environment),
        config.ai_chat_provider_id,
        enabled=config.ai_chat_enabled,
    )
    application.state.provider_configuration_service = ConfigurationService(
        operations_database,
        config.ai_configuration_environment,
        Keyrings(config.ai_keyring_directory),
        PolicyTrust(config.ai_policy_trust_directory, config.ai_configuration_environment),
        setup_enabled=config.ai_connection_setup_enabled,
    )
    application.state.provider_resolver = ProviderResolver(
        Keyrings(config.ai_keyring_directory),
        PolicyTrust(config.ai_policy_trust_directory, config.ai_configuration_environment),
        legacy=provider,
    )
    application.state.ai_service = (
        AIService(agents_database, provider, resolver=application.state.provider_resolver)
        if agents_database
        else None
    )
    application.state.rag_index_service = IndexService(
        operations_database, config.ai_configuration_environment
    )
    application.state.rag_source_activation = (
        RAGService(rag_database, None, None) if rag_database else None
    )
    application.state.rag_index_storage = storage
    application.state.rag_index_ingestion = IndexService(
        rag_database, config.ai_configuration_environment
    )
    if application.state.ai_service:
        application.state.provider_resolver.admission = ManagedAdmission(
            agents_database, application.state.provider_resolver, application.state.ai_service
        )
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
        AssessmentService(
            AssessmentRepository(assessment_database),
            exploratory=ExploratoryService(assessment_database),
        )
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
    application.state.console_repository = ConsoleRepository(operations_database, content_database)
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
        allow_headers=["Authorization", "Content-Type", "Idempotency-Key", "If-Match"],
    )
    application.include_router(health_router)
    application.include_router(v1_router)
    return application
