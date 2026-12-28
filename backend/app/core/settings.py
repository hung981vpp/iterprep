from functools import lru_cache
from urllib.parse import parse_qs, urlsplit
from uuid import UUID

from pydantic import SecretStr, ValidationInfo, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env", env_file_encoding="utf-8", extra="ignore", hide_input_in_errors=True
    )

    app_name: str = "IterPrep API"
    cors_origins: list[str] = ["http://localhost:8080", "http://localhost:8081"]
    supabase_url: str = ""
    supabase_service_role_key: SecretStr = SecretStr("")
    database_url: SecretStr = SecretStr("")
    learning_database_url: SecretStr = SecretStr("")
    content_database_url: SecretStr = SecretStr("")
    assessment_database_url: SecretStr = SecretStr("")
    agents_database_url: SecretStr = SecretStr("")
    rag_database_url: SecretStr = SecretStr("")
    maintenance_database_url: SecretStr = SecretStr("")
    operations_database_url: SecretStr = SecretStr("")
    provider_worker_database_url: SecretStr = SecretStr("")
    ai_configuration_environment: str = "unconfigured"
    ai_connection_setup_enabled: bool = False
    ai_chat_enabled: bool = False
    ai_chat_provider_id: UUID | None = None
    ai_keyring_directory: str = ""
    ai_policy_trust_directory: str = ""
    r2_endpoint: str = ""
    r2_bucket: str = ""
    r2_access_key: SecretStr = SecretStr("")
    r2_secret_key: SecretStr = SecretStr("")
    openai_api_key: SecretStr = SecretStr("")

    @field_validator("ai_chat_provider_id", mode="before")
    @classmethod
    def optional_chat_provider(cls, value):
        return None if isinstance(value, str) and not value.strip() else value

    @field_validator(
        "database_url",
        "learning_database_url",
        "content_database_url",
        "assessment_database_url",
        "agents_database_url",
        "rag_database_url",
        "maintenance_database_url",
        "operations_database_url",
        "provider_worker_database_url",
    )
    @classmethod
    def validate_database_url(cls, value: SecretStr, info: ValidationInfo) -> SecretStr:
        raw = value.get_secret_value()
        if not raw:
            return value
        url = urlsplit(raw)
        if url.scheme not in ("postgresql", "postgres") or not url.hostname:
            raise ValueError("DATABASE_URL must be a PostgreSQL connection URL")
        expected = {
            "database_url": "tn_identity_api",
            "learning_database_url": "tn_learning_api",
            "content_database_url": "tn_content_api",
            "assessment_database_url": "tn_assessment_api",
            "agents_database_url": "tn_agents_api",
            "rag_database_url": "tn_rag_api",
            "maintenance_database_url": "tn_ai_maintenance_api",
            "operations_database_url": "tn_operations_api",
            "provider_worker_database_url": "tn_provider_admin_worker_api",
        }[info.field_name]
        if not url.username or url.username.split(".")[0] != expected:
            raise ValueError("Database URL requires its dedicated module login")
        if parse_qs(url.query).get("sslmode") != ["verify-full"]:
            raise ValueError("DATABASE_URL requires TLS certificate and hostname verification")
        return value

    @field_validator("supabase_url")
    @classmethod
    def validate_supabase_url(cls, value: str) -> str:
        value = value.strip().rstrip("/")
        if not value:
            return value
        url = urlsplit(value)
        if (
            url.scheme != "https"
            or not url.hostname
            or url.username
            or url.password
            or url.path
            or url.query
            or url.fragment
        ):
            raise ValueError("SUPABASE_URL must be an HTTPS project origin")
        return value


@lru_cache
def get_settings() -> Settings:
    return Settings()
