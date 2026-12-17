from pathlib import Path
from types import SimpleNamespace

import pytest
from cryptography import x509

from app.core.database import DatabaseUnavailable, _check_identity_connection


def identity_connection(**changes):
    row = dict(
        name="tn_identity_api",
        can_set_identity=True,
        rolsuper=False,
        rolbypassrls=False,
        rolcreaterole=False,
        rolcreatedb=False,
        rolinherit=False,
        extra_roles=False,
    )
    row.update(changes)
    return SimpleNamespace(execute=lambda query, *params: SimpleNamespace(fetchone=lambda: row))


@pytest.mark.parametrize(
    "changes",
    [
        {"name": "postgres"},
        {"can_set_identity": False},
        {"rolsuper": True},
        {"rolbypassrls": True},
        {"rolcreaterole": True},
        {"rolcreatedb": True},
        {"rolinherit": True},
        {"extra_roles": True},
    ],
)
def test_pool_refuses_elevated_or_wrong_runtime_credentials(changes):
    with pytest.raises(DatabaseUnavailable):
        _check_identity_connection(identity_connection(**changes))


def test_restricted_identity_login_is_accepted():
    _check_identity_connection(identity_connection())


def test_bundled_ca_is_a_public_certificate_authority():
    import app.core.database as database

    cert_path = Path(database.__file__).parent / "certs/supabase-prod-ca-2021.crt"
    cert = x509.load_pem_x509_certificate(cert_path.read_bytes())
    assert cert.extensions.get_extension_for_class(x509.BasicConstraints).value.ca
    assert cert.issuer == cert.subject


def test_explicit_development_ca_preserves_verify_full_and_restricted_login(monkeypatch, tmp_path):
    from urllib.parse import urlencode

    import app.core.database as database

    captured = {}
    monkeypatch.setattr(database, "ConnectionPool", lambda *args, **kwargs: captured.update(kwargs))
    ca = tmp_path / "ca.pem"
    ca.write_bytes(b"test fixture")
    query = urlencode({"sslrootcert": str(ca), "sslmode": "disable"})
    database.ModuleDatabase(
        "postgresql://tn_learning_api@localhost/dev?" + query, role="tn_learning"
    )
    assert captured["kwargs"]["sslrootcert"] == str(ca)
    assert captured["kwargs"]["sslmode"] == "verify-full"
    assert captured["configure"] is not None


def test_explicit_ca_cannot_silently_fall_back(monkeypatch, tmp_path):
    import app.core.database as database

    monkeypatch.setattr(database, "ConnectionPool", lambda *a, **k: pytest.fail("Pool opened"))
    with pytest.raises(ValueError, match="CA file"):
        database.ModuleDatabase(
            "postgresql://tn_learning_api@localhost/dev?sslrootcert="
            + (tmp_path / "absent.pem").as_posix(),
            role="tn_learning",
        )
