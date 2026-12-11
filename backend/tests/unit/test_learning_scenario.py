import hashlib
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
from research.evaluation.learning_backend_scenario import execute  # noqa:E402


def test_learning_backend_scenario_is_byte_reproducible_and_manifest_hashes_files(tmp_path):
    a, b = tmp_path / "a", tmp_path / "b"
    ma, mb = execute(a), execute(b)
    assert (a / "deterministic-results.json").read_bytes() == (
        b / "deterministic-results.json"
    ).read_bytes()
    for directory, manifest in ((a, ma), (b, mb)):
        for name, record in manifest["artifacts"].items():
            assert hashlib.sha256((directory / name).read_bytes()).hexdigest() == record["sha256"]
        assert manifest["live_openai"] == manifest["live_r2"] == "NOT_RUN"
