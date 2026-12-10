from copy import deepcopy
from threading import Event, Lock, Thread
from types import SimpleNamespace
from uuid import uuid4

import pytest

from app.agents.worker import Scheduler
from app.assessment.comparison import compatible
from app.assessment.repository import AssessmentError


def test_scheduler_concurrency_and_graceful_shutdown_are_bounded():
    started, release, stop = Event(), Event(), Event()
    lock = Lock()
    counts = {"active": 0, "maximum": 0, "called": 0}

    def work(owner):
        with lock:
            counts["active"] += 1
            counts["called"] += 1
            counts["maximum"] = max(counts["maximum"], counts["active"])
            if counts["active"] == 2:
                started.set()
        assert release.wait(5)
        with lock:
            counts["active"] -= 1
        return SimpleNamespace(status="SUCCEEDED")

    s = Scheduler(None, SimpleNamespace(work_once=work), batch_size=4, concurrency=2)
    s.owners = lambda: (0, [uuid4() for _ in range(4)])
    results = []
    thread = Thread(target=lambda: results.append(s.tick(stop)))
    thread.start()
    try:
        assert started.wait(5)
        stop.set()
    finally:
        release.set()
    thread.join(5)
    assert not thread.is_alive() and counts["called"] == 2 and counts["maximum"] == 2
    assert results[0]["outcomes"].count("STOPPED") == 2


def test_empty_scheduler_waits_instead_of_busy_looping():
    class Stop:
        done = False
        waited = []

        def is_set(self):
            return self.done

        def wait(self, seconds):
            self.waited.append(seconds)
            self.done = True

    stop = Stop()
    s = Scheduler(None, None, poll_seconds=2.0)
    calls = []
    s.tick = lambda event: calls.append(event)
    s.run(stop)
    assert len(calls) == 1 and stop.waited == [2.0]


@pytest.mark.parametrize(
    "options",
    [
        {"batch_size": 0},
        {"batch_size": 101},
        {"concurrency": 0},
        {"concurrency": True},
        {"poll_seconds": float("nan")},
        {"poll_seconds": 0},
    ],
)
def test_scheduler_rejects_invalid_operational_bounds(options):
    with pytest.raises(ValueError):
        Scheduler(None, None, **options)


def scopes():
    return {
        "goal_id": "SYNTHETIC",
        "framework_id": "SYNTHETIC",
        "framework_version": 1,
        "scale_key": "SYNTHETIC-scale",
        "target_scale_link": {"link_version": 1, "evidence_ref": "SYNTHETIC"},
        "measurement_mode": "CALIBRATED",
        "skills": {"SYNTHETIC-skill": {"target_theta": 0.0, "weight": 1.0}},
        "parameters": {
            "SYNTHETIC-question": {"kind": "CALIBRATED", "scale_key": "SYNTHETIC-scale"}
        },
    }


@pytest.mark.parametrize(
    "field,value",
    [
        ("scale_key", "other"),
        ("framework_version", 2),
        ("measurement_mode", "EXPLORATORY"),
        ("target_scale_link", {"link_version": 2}),
        ("skills", {}),
    ],
)
def test_comparison_rejects_incompatible_scope_and_target_versions(field, value):
    before = scopes()
    after = deepcopy(before)
    after[field] = value
    with pytest.raises(AssessmentError):
        compatible(before, after)


def test_comparison_rejects_missing_or_provisional_parameters():
    before = scopes()
    compatible(before, deepcopy(before))
    after = deepcopy(before)
    after["parameters"] = {}
    with pytest.raises(AssessmentError):
        compatible(before, after)
    after = deepcopy(before)
    after["parameters"]["SYNTHETIC-question"]["kind"] = "PROVISIONAL"
    with pytest.raises(AssessmentError):
        compatible(before, after)
