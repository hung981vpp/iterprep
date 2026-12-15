"""CI-only module sharding, exhaustive result verification and wall-clock benchmarking."""

import argparse
import hashlib
import json
import os
import sys
import time
import xml.etree.ElementTree as ET
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
NATIVE = "tests/integration/test_assessment_native.py"
SHARDS = tuple(str(i) for i in range(5))
BASELINE = ROOT / ".github/ci/backend-baseline-49452827288.json"


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes((json.dumps(value, sort_keys=True, indent=2) + "\n").encode("utf-8"))


def inventory_hash(nodes):
    return hashlib.sha256(("\n".join(sorted(nodes)) + "\n").encode("utf-8")).hexdigest()


def plan(backend, weights):
    files = sorted(
        p.relative_to(backend).as_posix()
        for p in (backend / "tests").rglob("*.py")
        if p.name.startswith("test_") or p.name.endswith("_test.py")
    )
    if NATIVE not in files:
        raise ValueError("Native PostgreSQL module missing")
    groups = {i: [] for i in SHARDS}
    loads = {i: 0.0 for i in SHARDS}
    groups["0"].append(NATIVE)
    loads["0"] = weights.get(NATIVE, 90.0)
    # Whole modules retain fixture order/scope; new modules are always included.
    for file in sorted((f for f in files if f != NATIVE), key=lambda f: (-weights.get(f, 5.0), f)):
        shard = min(SHARDS[1:], key=lambda i: (loads[i], i))
        groups[shard].append(file)
        loads[shard] += weights.get(file, 5.0)
    return {"groups": {i: sorted(v) for i, v in groups.items()}, "estimated_seconds": loads}


def stable_node_id(item):
    """Source-pinned test identity; random parameter labels are display data only."""
    callspec = getattr(item, "callspec", None)
    if callspec is None:
        return item.nodeid
    base = item.nodeid.split("[", 1)[0]
    indices = json.dumps(callspec.indices, sort_keys=True, separators=(",", ":"))
    return base + "[" + indices + "]"


class ShardPlugin:
    def __init__(self, backend, shard, output, assignment):
        self.backend, self.shard, self.output, self.assignment = backend, shard, output, assignment
        self.all_nodes, self.selected, self.calls, self.skips = [], [], [], []
        self.identities = {}
        self.runtime_nodes = []
        self.started = time.monotonic()

    def pytest_collection_modifyitems(self, session, config, items):
        self.identities = {item.nodeid: stable_node_id(item) for item in items}
        self.all_nodes = sorted(self.identities.values())
        if len(self.identities) != len(items) or len(set(self.all_nodes)) != len(self.all_nodes):
            raise ValueError("Duplicate collected node IDs")
        assigned = set(self.assignment["groups"][self.shard])
        known = {p for paths in self.assignment["groups"].values() for p in paths}
        selected, deselected = [], []
        for item in items:
            file = item.path.relative_to(self.backend).as_posix()
            if file not in known:
                raise ValueError("Unassigned collected test module: " + file)
            (selected if file in assigned else deselected).append(item)
        self.runtime_nodes = sorted(item.nodeid for item in selected)
        self.selected = sorted(self.identities[node] for node in self.runtime_nodes)
        if not self.selected:
            raise ValueError("Empty shard")
        config.hook.pytest_deselected(items=deselected)
        items[:] = selected

    def pytest_runtest_logreport(self, report):
        if report.skipped:
            self.skips.append(self.identities[report.nodeid])
        if report.when == "call" and report.passed:
            self.calls.append(self.identities[report.nodeid])

    def pytest_sessionfinish(self, session, exitstatus):
        complete = (
            int(exitstatus) == 0
            and not self.skips
            and sorted(self.calls) == self.selected
            and bool(self.selected)
        )
        if not complete:
            session.exitstatus = 1
        write_json(
            self.output / "report.json",
            {
                "version": 2,
                "identity_scheme": "PYTEST_PARAMETER_INDICES_V1",
                "selected_runtime_nodeids": self.runtime_nodes,
                "shard": self.shard,
                "source_sha": os.environ.get("GITHUB_SHA", "LOCAL"),
                "inventory": self.all_nodes,
                "inventory_sha256": inventory_hash(self.all_nodes),
                "selected": self.selected,
                "passed": sorted(self.calls),
                "skipped": self.skips,
                "complete": complete,
                "elapsed_seconds": time.monotonic() - self.started,
                "native": self.shard == "0",
            },
        )


def run(shard, output):
    import pytest

    backend = ROOT / "backend"
    if shard == "0" and (
        not os.environ.get("ITERPREP_NATIVE_TEST_DSN")
        or os.environ.get("ITERPREP_NATIVE_DISPOSABLE") != "1"
    ):
        raise ValueError(
            "Native shard requires explicit disposable PostgreSQL; skipping is not PASS"
        )
    output = output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    assignment = plan(backend, json.loads(BASELINE.read_text())["module_estimates_seconds"])
    plugin = ShardPlugin(backend, shard, output, assignment)
    # CI cwd is backend. No xdist/shared fixture concurrency within this process.
    return int(
        pytest.main(
            ["tests", "-v", "-p", "no:cacheprovider", "--junitxml=" + str(output / "junit.xml")],
            plugins=[plugin],
        )
    )


def verify(directory, source_sha):
    reports = [json.loads(p.read_text(encoding="utf-8")) for p in directory.rglob("report.json")]
    if sorted(r["shard"] for r in reports) != list(SHARDS):
        raise ValueError("Missing, extra or duplicate shard reports")
    reference, selected = reports[0]["inventory"], []
    if not reference or len(reference) != len(set(reference)):
        raise ValueError("Invalid complete inventory")
    for r in reports:
        if (
            r["version"] != 2
            or r["identity_scheme"] != "PYTEST_PARAMETER_INDICES_V1"
            or r["source_sha"] != source_sha
            or r["inventory"] != reference
            or r["inventory_sha256"] != inventory_hash(reference)
            or r["passed"] != r["selected"]
            or r["skipped"]
            or r["complete"] is not True
            or not r["selected"]
            or r["native"] != (r["shard"] == "0")
        ):
            raise ValueError("Incomplete/incompatible shard evidence")
        xmls = list(directory.rglob("junit.xml"))
        matching = [
            p
            for p in xmls
            if (p.parent / "report.json").exists()
            and json.loads((p.parent / "report.json").read_text())["shard"] == r["shard"]
        ]
        if len(matching) != 1:
            raise ValueError("Missing or duplicate JUnit evidence")
        suite = ET.parse(matching[0]).getroot()
        cases = list(suite.iter("testcase"))
        if len(cases) != len(r["selected"]) or any(
            c.find(tag) is not None for c in cases for tag in ("failure", "error", "skipped")
        ):
            raise ValueError("JUnit failures, skips or count mismatch")
        selected.extend(r["selected"])
    if sorted(selected) != reference or len(set(selected)) != len(selected):
        raise ValueError("Tests omitted or executed in multiple shards")
    native = [n for n in selected if n.split("::", 1)[0] == NATIVE]
    native_report = next(r for r in reports if r["shard"] == "0")
    if not native or sorted(native) != native_report["selected"]:
        raise ValueError("Native PostgreSQL coverage not isolated/exhaustive")
    return {
        "passed": len(selected),
        "native_postgresql_included": len(native),
        "failed": 0,
        "skipped": 0,
        "inventory_sha256": inventory_hash(reference),
    }


def require_dependencies(needs):
    if set(needs) != {"backend-tests", "backend-quality", "backend-smoke"} or any(
        job["result"] != "success" for job in needs.values()
    ):
        raise ValueError("All backend checks must succeed; skipped/cancelled is not success")


def timestamp(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def benchmark(baseline, current):
    if current["status"] != "completed" or current["conclusion"] != "success":
        raise ValueError("Only successful completed runs can substantiate a benchmark")
    baseline_backend = next(j for j in baseline["jobs"] if j["name"] == "backend")
    current_backend = next(j for j in current["jobs"] if j["name"] == "backend")
    start_old, start_new = timestamp(baseline["createdAt"]), timestamp(current["createdAt"])
    old = (timestamp(baseline_backend["completedAt"]) - start_old).total_seconds()
    new = (timestamp(current_backend["completedAt"]) - start_new).total_seconds()
    # Workflow end uses actual job completion, not updatedAt (which includes later metadata).
    old_all = max(timestamp(j["completedAt"]) for j in baseline["jobs"]) - start_old
    new_all = max(timestamp(j["completedAt"]) for j in current["jobs"]) - start_new
    return {
        "baseline_run": baseline["databaseId"],
        "current_run": current["databaseId"],
        "source_sha": current["headSha"],
        "backend_gate_seconds": {"baseline": old, "current": new},
        "backend_reduction_percent": 100 * (1 - new / old),
        "workflow_seconds": {
            "baseline": old_all.total_seconds(),
            "current": new_all.total_seconds(),
        },
        "workflow_reduction_percent": 100 * (1 - new_all / old_all),
        "target_percent": 50,
        "target_met": new <= old / 2 and new_all <= old_all / 2,
        "note": (
            "Observed wall-clock includes queue/setup/gate overhead. "
            "Cache warmth/runners vary; no universal speedup claim."
        ),
    }


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("run")
    p.add_argument("--shard", choices=SHARDS, required=True)
    p.add_argument("--output", type=Path, required=True)
    p = sub.add_parser("verify")
    p.add_argument("--directory", type=Path, required=True)
    p.add_argument("--sha", required=True)
    sub.add_parser("dependencies")
    p = sub.add_parser("plan")
    p = sub.add_parser("benchmark")
    p.add_argument("--run", type=Path, required=True)
    p.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.command == "run":
        return run(args.shard, args.output)
    if args.command == "dependencies":
        require_dependencies(json.loads(os.environ["NEEDS_JSON"]))
    elif args.command == "verify":
        result = verify(args.directory, args.sha)
        print(json.dumps(result, indent=2))
        summary = os.environ.get("GITHUB_STEP_SUMMARY")
        if summary:
            with open(summary, "a", encoding="utf-8") as f:
                f.write("Backend exhaustive shard verification: " + json.dumps(result) + "\n")
    elif args.command == "plan":
        print(
            json.dumps(
                plan(
                    ROOT / "backend", json.loads(BASELINE.read_text())["module_estimates_seconds"]
                ),
                indent=2,
            )
        )
    else:
        result = benchmark(
            json.loads(BASELINE.read_text()), json.loads(args.run.read_text(encoding="utf-8-sig"))
        )
        write_json(args.output, result)
        print(json.dumps(result, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
