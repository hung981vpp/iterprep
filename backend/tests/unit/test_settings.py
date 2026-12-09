import pytest
from pydantic import ValidationError

from app.core.settings import Settings


def test_project_origin_is_normalized():
    assert (
        Settings(_env_file=None, supabase_url=" https://project.supabase.co/ ").supabase_url
        == "https://project.supabase.co"
    )


@pytest.mark.parametrize(
    "url",
    [
        "http://project.supabase.co",
        "https://user:password@project.supabase.co",
        "https://project.supabase.co/auth/v1",
        "https://project.supabase.co?query=1",
        "https://project.supabase.co#fragment",
        "not-a-url",
    ],
)
def test_invalid_project_origin_is_rejected(url):
    with pytest.raises(ValidationError):
        Settings(_env_file=None, supabase_url=url)


@pytest.mark.parametrize(
    "url",
    [
        "postgresql://postgres:password@db.example/postgres?sslmode=verify-full",
        "postgresql://tn_identity_api:password@db.example/postgres?sslmode=require",
        "postgresql://tn_identity_api:password@db.example/postgres?sslmode=disable",
        "https://db.example",
    ],
)
def test_database_rejects_admin_credentials_or_unverified_tls(url):
    with pytest.raises(ValidationError):
        Settings(_env_file=None, database_url=url)


def test_capability_logins_cannot_be_interchanged():
    identity = "postgresql://tn_identity_api:password@db.example/postgres?sslmode=verify-full"
    learning = "postgresql://tn_learning_api:password@db.example/postgres?sslmode=verify-full"
    assert Settings(_env_file=None, database_url=identity, learning_database_url=learning)
    with pytest.raises(ValidationError):
        Settings(_env_file=None, database_url=learning)
    with pytest.raises(ValidationError):
        Settings(_env_file=None, learning_database_url=identity)


def test_content_requires_its_own_verified_database_login():
    value = "postgresql://tn_content_api:password@db.example/postgres?sslmode=verify-full"
    assert Settings(_env_file=None, content_database_url=value)
    for incorrect in (
        value.replace("tn_content_api", "tn_identity_api"),
        value.replace("verify-full", "require"),
    ):
        with pytest.raises(ValidationError):
            Settings(_env_file=None, content_database_url=incorrect)
