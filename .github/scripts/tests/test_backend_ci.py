"""Synthetic CI tooling checks; no application/database/provider behavior is changed."""

import copy
import importlib.util
import json
import shutil
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "backend_ci.py"
spec = importlib.util.spec_from_file_location("backend_ci", SCRIPT)
ci = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ci)


class BackendCITests(unittest.TestCase):
    def test_module_partition_is_exhaustive_deterministic_and_balanced(self):
        weights = json.loads(ci.BASELINE.read_text())["module_estimates_seconds"]
        assignment = ci.plan(ci.ROOT / "backend", weights)
        groups = assignment["groups"]
        self.assertEqual(groups["0"], [ci.NATIVE])
        files = [p for group in groups.values() for p in group]
        expected = {
            p.relative_to(ci.ROOT / "backend").as_posix()
            for p in (ci.ROOT / "backend/tests").rglob("*.py")
            if p.name.startswith("test_") or p.name.endswith("_test.py")
        }
        self.assertEqual(set(files), expected)
        self.assertEqual(len(files), len(expected))
        self.assertEqual(
            assignment, ci.plan(ci.ROOT / "backend", dict(reversed(list(weights.items()))))
        )
        loads = list(assignment["estimated_seconds"].values())[1:]
        self.assertLess(max(loads), sum(loads) / len(loads) * 1.15)

    def test_new_modules_are_included_and_native_cannot_disappear(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for name in (ci.NATIVE, "tests/unit/test_new.py", "tests/unit/new_test.py"):
                p = root / name
                p.parent.mkdir(parents=True, exist_ok=True)
                p.touch()
            result = ci.plan(root, {})
            self.assertEqual(sum(map(len, result["groups"].values())), 3)
            (root / ci.NATIVE).unlink()
            with self.assertRaises(ValueError):
                ci.plan(root, {})

    def evidence(self, root):
        nodes = [ci.NATIVE + "::test_synthetic_native"] + [
            f"tests/unit/test_synthetic_{i}.py::test_case" for i in range(1, 5)
        ]
        nodes.sort()
        for i in ci.SHARDS:
            selected = [
                n
                for n in nodes
                if (
                    n.startswith(ci.NATIVE)
                    if i == "0"
                    else n.startswith(f"tests/unit/test_synthetic_{i}.py")
                )
            ]
            ci.write_json(
                root / i / "report.json",
                {
                    "version": 2,
                    "identity_scheme": "PYTEST_PARAMETER_INDICES_V1",
                    "shard": i,
                    "source_sha": "SYNTHETIC_SHA",
                    "inventory": nodes,
                    "inventory_sha256": ci.inventory_hash(nodes),
                    "selected": selected,
                    "passed": selected,
                    "skipped": [],
                    "native": i == "0",
                    "complete": True,
                },
            )
            (root / i / "junit.xml").write_text(
                '<testsuites><testsuite><testcase name="synthetic"/></testsuite></testsuites>'
            )

    def test_parameter_indices_preserve_cases_without_random_display_ids(self):
        def item(label, index):
            return SimpleNamespace(
                nodeid="tests/test_dynamic.py::test_endpoint[" + label + "]",
                callspec=SimpleNamespace(indices={"path": index}),
            )

        first, second = item("SYNTHETIC_UUID_A", 0), item("SYNTHETIC_UUID_B", 0)
        self.assertEqual(ci.stable_node_id(first), ci.stable_node_id(second))
        self.assertNotEqual(
            ci.stable_node_id(first), ci.stable_node_id(item("SYNTHETIC_UUID_A", 1))
        )
        self.assertEqual(first.nodeid, "tests/test_dynamic.py::test_endpoint[SYNTHETIC_UUID_A]")
        plain = SimpleNamespace(nodeid="tests/test_dynamic.py::test_plain")
        self.assertEqual(ci.stable_node_id(plain), plain.nodeid)

    def test_real_pytest_plugin_retains_random_runtime_labels_and_both_cases(self):
        import pytest

        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "tests").mkdir()
            file = root / "tests/test_dynamic.py"
            file.write_text(
                "from uuid import uuid4\nimport pytest\n"
                "@pytest.mark.parametrize('path',[str(uuid4()),str(uuid4())])\n"
                "def test_endpoint(path):\n    assert path\n"
            )
            assignment = {"groups": {"1": ["tests/test_dynamic.py"]}}
            plugin = ci.ShardPlugin(root, "1", root / "report", assignment)
            result = pytest.main([str(file), "-q", "-p", "no:cacheprovider"], plugins=[plugin])
            self.assertEqual(int(result), 0)
            report = json.loads((root / "report/report.json").read_text())
            self.assertTrue(report["complete"])
            self.assertEqual(len(report["selected"]), 2)
            self.assertEqual(report["selected"], report["passed"])
            self.assertTrue(all('"path":' in n for n in report["selected"]))
            self.assertTrue(all('"path":' not in n for n in report["selected_runtime_nodeids"]))

    def test_aggregation_accepts_all_once_only_evidence(self):
        with tempfile.TemporaryDirectory() as folder:
            self.evidence(Path(folder))
            result = ci.verify(Path(folder), "SYNTHETIC_SHA")
            self.assertEqual(result["passed"], 5)
            self.assertEqual(result["native_postgresql_included"], 1)
            self.assertEqual(result["skipped"], 0)

    def test_aggregation_rejects_invalid_incomplete_or_mismatched_reports(self):
        changes = [
            {"version": 1},
            {"identity_scheme": "DISPLAY_NODE_ID"},
            {"complete": False},
            {"source_sha": "OTHER"},
            {"skipped": ["x"]},
            {"passed": []},
            {"inventory_sha256": "forged"},
            {"inventory": []},
            {"selected": []},
            {"native": True},
        ]
        for change in changes:
            with self.subTest(change=change), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                self.evidence(root)
                p = root / "1/report.json"
                report = json.loads(p.read_text())
                report.update(change)
                ci.write_json(p, report)
                with self.assertRaises(ValueError):
                    ci.verify(root, "SYNTHETIC_SHA")

    def test_aggregation_rejects_missing_or_duplicate_artifacts_and_junit_skips(self):
        for fault in ("missing", "duplicate", "missing-junit", "skipped-junit"):
            with self.subTest(fault=fault), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                self.evidence(root)
                if fault == "missing":
                    (root / "1/report.json").unlink()
                elif fault == "duplicate":
                    shutil.copytree(root / "1", root / "duplicate")
                elif fault == "missing-junit":
                    (root / "1/junit.xml").unlink()
                else:
                    (root / "1/junit.xml").write_text(
                        "<testsuite><testcase><skipped/></testcase></testsuite>"
                    )
                with self.assertRaises(ValueError):
                    ci.verify(root, "SYNTHETIC_SHA")

    def test_missing_or_duplicate_node_execution_is_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            self.evidence(root)
            for i in ("1", "2"):
                p = root / i / "report.json"
                r = json.loads(p.read_text())
                r["selected"] = r["passed"] = ["tests/unit/test_synthetic_1.py::test_case"]
                ci.write_json(p, r)
            with self.assertRaises(ValueError):
                ci.verify(root, "SYNTHETIC_SHA")

    def test_native_shard_refuses_to_turn_missing_postgres_into_pass(self):
        with patch.dict("os.environ", {}, clear=True), self.assertRaises(ValueError):
            ci.run("0", Path("unused"))

    def test_required_gate_rejects_failures_skips_cancellations_and_missing_jobs(self):
        good = {
            k: {"result": "success"} for k in ("backend-tests", "backend-quality", "backend-smoke")
        }
        ci.require_dependencies(good)
        for status in ("failure", "skipped", "cancelled"):
            with self.subTest(status=status):
                bad = copy.deepcopy(good)
                bad["backend-tests"]["result"] = status
                with self.assertRaises(ValueError):
                    ci.require_dependencies(bad)
        with self.assertRaises(ValueError):
            ci.require_dependencies({})

    def test_benchmark_uses_critical_path_not_sum_of_parallel_jobs(self):
        old = {
            "databaseId": 1,
            "createdAt": "2026-01-01T00:00:00Z",
            "jobs": [
                {"name": "backend", "completedAt": "2026-01-01T00:10:00Z"},
                {"name": "backend-image", "completedAt": "2026-01-01T00:11:00Z"},
            ],
        }
        new = {
            "databaseId": 2,
            "headSha": "SYNTHETIC",
            "status": "completed",
            "conclusion": "success",
            "createdAt": "2026-01-01T00:00:00Z",
            "jobs": [
                {"name": "backend", "completedAt": "2026-01-01T00:03:00Z"},
                {"name": "backend-tests (0)", "completedAt": "2026-01-01T00:02:50Z"},
                {"name": "backend-image", "completedAt": "2026-01-01T00:04:00Z"},
            ],
        }
        result = ci.benchmark(old, new)
        self.assertEqual(result["backend_reduction_percent"], 70)
        self.assertTrue(result["target_met"])
        self.assertEqual(result["workflow_seconds"]["current"], 240)
        new["status"] = "in_progress"
        with self.assertRaises(ValueError):
            ci.benchmark(old, new)

    def test_workflow_preserves_original_merge_gate_and_all_smoke_commands(self):
        workflow = (ci.ROOT / ".github/workflows/checks.yml").read_text()
        self.assertIn("  backend:\n    if: ${{ always() }}", workflow)
        self.assertIn("needs: [backend-quality, backend-smoke, backend-tests]", workflow)
        self.assertIn("needs: [flutter, database, backend]", workflow)
        self.assertIn("fail-fast: false", workflow)
        self.assertIn("cancel-in-progress: true", workflow)
        for script in (
            "tests/provider_transport/run_native.py",
            "rasch_simulation.py",
            "diagnosis_simulation.py",
            "gacat_simulation.py",
            "ai_rag_evaluation.py",
            "learning_backend_scenario.py",
        ):
            self.assertIn(script, workflow)


if __name__ == "__main__":
    unittest.main()
