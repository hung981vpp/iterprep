"""A6 offline preparation must never become execution or manufactured evidence."""

import hashlib
import json
import socket
from pathlib import Path
from uuid import uuid4

import pytest

from app.agents.provider_configuration.acceptance import (
    main,
    preparation,
    read_embedding,
    write_preparation,
)
from app.agents.provider_configuration.crypto import sha
from app.agents.provider_runtime.probes import schema_hash
from app.agents.provider_runtime.worker import PROBE_INPUT, PROBE_TEXTS
from app.agents.provider_transport.contracts import ProviderSpec


def embedding():
    ref = dict(id=str(uuid4()), version=1, sha256="1" * 64, environment="test_offline")
    return ProviderSpec.model_validate_json(
        json.dumps(
            {
                "ref": ref,
                "security_ref": ref,
                "credential_id": str(uuid4()),
                "purpose": "EMBEDDING",
                "adapter": "OPENAI_EMBEDDINGS_V1",
                "profile": "STANDARD_V1",
                "bearer_mode": "REQUIRED",
                "base_url": "https://embedding.example/v1",
                "model": "SYNTHETIC-embedding",
                "dimensions": 3,
                "dimensions_mode": "EXPLICIT",
                "embedding_space": ref,
            }
        )
    )


def test_matrix_pins_production_schemas_and_keeps_live_and_quality_unverified():
    report = preparation()
    assert report["external_calls"] == 0
    assert not report["ready_for_live_execution"] and not report["ready_for_activation"]
    assert report["embedding_decision"] == "UNDECIDED"
    assert report["generation_candidate"]["model"] == "gpt-6-luna"
    for probe in report["probes"]:
        assert probe["status"] == "NOT_RUN"
        assert probe["evidence_class"] == "NO_EXECUTION_EVIDENCE"
        if probe["purpose"] == "GENERATION":
            assert probe["schema_sha256"] == schema_hash(probe["probe_kind"], "GENERATION")
            assert probe["input_sha256"] == sha(PROBE_INPUT)
        else:
            assert probe["schema_sha256"] is None
            assert probe["input_sha256"] == sha(PROBE_TEXTS[: probe["embedding_text_count"]])
    assert {g["id"]: g["status"] for g in report["additional_gates"]}[
        "ACTIVE_AI_V2_POSITIVE_INTEGRATION"
    ] == "OPERATIONAL_LIVE_EVIDENCE_REQUIRED"


def test_embedding_selection_is_independent_and_exact_registry_changes_schema_hash():
    spec = embedding()
    first = preparation(spec, "SYNTHETIC-registry-A")
    second = preparation(spec, "SYNTHETIC-registry-B")
    assert first["generation_candidate"] == second["generation_candidate"]
    for i in (2, 3):
        probe = first["probes"][i]
        assert probe["schema_sha256"] == schema_hash(
            probe["probe_kind"], "EMBEDDING", registry_id="SYNTHETIC-registry-A", dimensions=3
        )
        assert probe["schema_sha256"] != second["probes"][i]["schema_sha256"]
    assert not first["ready_for_live_execution"]
    assert first["registry_binding_status"] == "NOT_DB_VERIFIED"


@pytest.mark.parametrize(
    "with_spec,registry", [(True, None), (False, "registry"), (True, "bad/id")]
)
def test_partial_embedding_proposal_cannot_infer_registry(with_spec, registry):
    with pytest.raises(ValueError):
        preparation(embedding() if with_spec else None, registry)


def test_report_bytes_reproducible_hashes_exact_file_and_history_is_not_overwritten(tmp_path):
    report = preparation()
    hashes = [write_preparation(tmp_path / name, report) for name in ("run-1", "run-2")]
    assert hashes[0] == hashes[1]
    raw = (tmp_path / "run-1/requirements.json").read_bytes()
    assert raw.endswith(b"\n") and b"\r\n" not in raw
    manifest = json.loads((tmp_path / "run-1/manifest.json").read_bytes())
    assert manifest["files"][0]["sha256"] == hashlib.sha256(raw).hexdigest() == hashes[0]
    assert manifest["files"][0]["bytes"] == len(raw)
    with pytest.raises(FileExistsError):
        write_preparation(tmp_path / "run-1", {"overwritten": True})
    assert (tmp_path / "run-1/requirements.json").read_bytes() == raw


def test_cli_no_network_no_environment_keys_and_no_execution_flag(tmp_path, monkeypatch, capsys):
    def no_network(*args, **kwargs):
        raise AssertionError("Offline preparation attempted network access")

    monkeypatch.setattr(socket, "socket", no_network)
    monkeypatch.setenv("OPENAI_API_KEY", "SYNTHETIC_SECRET_DO_NOT_READ")
    assert main(["--output", str(tmp_path / "new")]) == 0
    output = capsys.readouterr().out
    assert "PREPARED_NOT_AUTHORIZED" in output and "SYNTHETIC_SECRET_DO_NOT_READ" not in output
    with pytest.raises(SystemExit):
        main(["--output", str(tmp_path / "forbidden"), "--allow-live-provider-cost"])
    assert not (tmp_path / "forbidden").exists()


@pytest.mark.parametrize("field", ["bearer", "vendor", "headers", "credential", "api_key"])
def test_secret_bearing_spec_is_rejected_without_echo(tmp_path, capsys, field):
    path = tmp_path / "spec.json"
    path.write_text(json.dumps({**embedding().model_dump(mode="json"), field: "SYNTHETIC-CANARY"}))
    assert (
        main(
            [
                "--output",
                str(tmp_path / "out"),
                "--embedding-spec",
                str(path),
                "--embedding-registry-id",
                "SYNTHETIC-registry",
            ]
        )
        == 1
    )
    captured = capsys.readouterr()
    assert "SYNTHETIC-CANARY" not in captured.out + captured.err
    assert not (tmp_path / "out").exists()


def test_oversized_spec_and_wrong_purpose_are_rejected(tmp_path):
    path = tmp_path / "big.json"
    path.write_bytes(b"x" * 32769)
    with pytest.raises(ValueError):
        read_embedding(path)
    raw = embedding().model_dump(mode="json")
    raw.update(purpose="GENERATION", adapter="OPENAI_RESPONSES_V1")
    for key in ("dimensions", "dimensions_mode", "embedding_space"):
        raw.pop(key)
    with pytest.raises(ValueError):
        preparation(ProviderSpec.model_validate_json(json.dumps(raw)), "SYNTHETIC-registry")


def test_cli_wrapper_is_offline_and_does_not_import_settings():
    root = Path(__file__).resolve().parents[3]
    wrapper = (root / "scripts/prepare_provider_acceptance.py").read_text()
    assert "provider_configuration.acceptance import main" in wrapper
    assert "Settings(" not in wrapper and "load_dotenv" not in wrapper
