"""GACAT transaction, frozen policy, legacy and secure projection regressions."""

import json
from copy import deepcopy
from uuid import uuid4

import pytest
from adaptive_fixture import install_adaptive
from assessment_fixture import build_fixture
from diagnosis_fixture import install_diagnosis, knowledge_rows
from pg_support import Bridge, Database
from psycopg.types.json import Jsonb

from app.assessment import adaptive
from app.assessment.repository import AssessmentError
from app.assessment.service import AssessmentService


@pytest.fixture
def env():
    db = Bridge()
    try:
        yield build_fixture(db, lambda db: Database(db, "tn_assessment"))
    finally:
        db.close()


@pytest.mark.parametrize("strategy", ["GACAT_V1", "IRT_CAT_V1", "RULE_BASED_V1", "RANDOM_V1"])
def test_real_frozen_selector_trace_replay_restore_and_safe_dto(env, strategy):
    install_diagnosis(env)
    install_adaptive(env, strategy)
    session = env.service.start(env.user, env.goal, uuid4())
    item = env.repository.issued(env.db, session.id)
    trace = item["selection_trace"]
    assert trace["method"] == strategy and trace["components"]["G"] > 0
    assert trace["model_fingerprints"] and trace["candidate_count"] == 8
    assert (
        trace["scope_fingerprint"]
        == env.repository.session(env.db, session.id)["scope_snapshot"]["measurement_hash"]
    )
    before = knowledge_rows(env, session.id)
    assert (
        AssessmentService(env.repository, allow_test_configs=True).get(env.user, session.id)
        == session
    )
    key = uuid4()
    after = env.service.answer(env.user, session.id, session.current_item.item_id, "B", key)
    replay = env.service.answer(env.user, session.id, session.current_item.item_id, "B", key)
    assert replay == after and after.answered_count == 1
    now = knowledge_rows(env, session.id)
    assert (
        sum(v["knowledge_diagnosis"]["states"][0]["observation_count"] for v in now.values()) == 1
    )
    assert before[str(session.current_item.skill_id)] != now[str(session.current_item.skill_id)]
    assert env.db.scalar("select count(*) as id from app_private.question_exposures") == 2
    serialized = json.dumps(after.model_dump(mode="json"))
    for secret in (
        "selection_trace",
        "posterior",
        "correct_option",
        "explanation",
        "distractor_tags",
        "likelihood",
        "components",
        "candidate_count",
        "parameter_id",
    ):
        assert secret not in serialized
    assert env.repository.issued(env.db, session.id)["selection_trace"]["method"] == strategy


def test_missing_model_explicit_zero_no_redistribution_and_legacy_override_not_used(env):
    install_adaptive(env)

    class BrokenLegacySelector:
        def select(self, *args):
            raise AssertionError("New strategy must not call legacy injection")

    env.service.selector = BrokenLegacySelector()
    session = env.service.start(env.user, env.goal, uuid4())
    trace = env.repository.issued(env.db, session.id)["selection_trace"]
    assert (
        trace["components"]["G"] == 0 and trace["missing_diagnosis_reason"] == "NO_APPLICABLE_MODEL"
    )
    assert trace["weights"] == {"alpha": 0.4, "beta": 0.3, "gamma": 0.2, "delta": 0.1}
    assert trace["contributions"]["G"] == 0


def test_scoring_failure_rolls_back_answer_posterior_diagnosis_exposure_receipt_audit(
    env, monkeypatch
):
    install_diagnosis(env)
    install_adaptive(env)
    session = env.service.start(env.user, env.goal, uuid4())
    before = knowledge_rows(env, session.id)
    counts = {
        table: env.db.scalar(f"select count(*) as id from app_private.{table}")
        for table in ("assessment_items", "question_exposures", "request_receipts", "audit_events")
    }

    def fail(*args):
        raise ValueError("Activated strategy failed")

    monkeypatch.setattr(adaptive, "select", fail)
    with pytest.raises(AssessmentError, match="selection_failed"):
        env.service.answer(env.user, session.id, session.current_item.item_id, "A", uuid4())
    assert knowledge_rows(env, session.id) == before
    assert env.service.get(env.user, session.id) == session
    assert all(
        env.db.scalar(f"select count(*) as id from app_private.{table}") == n
        for table, n in counts.items()
    )


def test_start_scoring_failure_creates_no_session(env, monkeypatch):
    install_adaptive(env)

    def fail(*args):
        raise ValueError("bad score")

    monkeypatch.setattr(adaptive, "select", fail)
    with pytest.raises(AssessmentError, match="selection_failed"):
        env.service.start(env.user, env.goal, uuid4())
    assert env.db.scalar("select count(*) as id from app_private.assessments") == 0
    assert env.db.scalar("select count(*) as id from app_private.question_exposures") == 0


def test_frozen_policy_survives_new_published_config_and_legacy_snapshot(env):
    legacy = env.service.start(env.user, env.goal, uuid4())
    legacy_scope = env.repository.session(env.db, legacy.id)["scope_snapshot"]
    assert "adaptive_selection" not in legacy_scope["policy"]
    install_adaptive(env)
    assert env.service.get(env.user, legacy.id) == legacy
    after = env.service.answer(env.user, legacy.id, legacy.current_item.item_id, "A", uuid4())
    assert (
        env.repository.issued(env.db, legacy.id)["selection_trace"]["method"]
        == "ROUND_ROBIN_UUID_V1"
    )
    env.service.transition(env.user, legacy.id, "cancel", uuid4())
    session = env.service.start(env.user, env.goal, uuid4())
    scope = deepcopy(env.repository.session(env.db, session.id)["scope_snapshot"])
    install_adaptive(env, "IRT_CAT_V1")
    assert env.repository.session(env.db, session.id)["scope_snapshot"] == scope
    assert env.service.get(env.user, session.id) == session and after.answered_count == 1
    assert env.repository.issued(env.db, session.id)["selection_trace"]["method"] == "GACAT_V1"


@pytest.mark.parametrize(
    "change", ["missing", "mismatch", "coverage", "unversioned_exclusion", "wrong_framework"]
)
def test_invalid_server_selection_configuration_fails_closed(env, change):
    def transform(s):
        p = s["assessment_service"]
        if change == "missing":
            p.pop("adaptive_selection")
        if change == "mismatch":
            p["selection"] = "IRT_CAT_V1"
        if change == "coverage":
            p["adaptive_selection"]["coverage"][0]["targets"][str(env.skills[0])] = 99
        if change == "unversioned_exclusion":
            s["exclusions"] = {"ignored": "must reject"}
        if change == "wrong_framework":
            p["adaptive_selection"]["coverage"][0]["framework_version"] = 2

    install_adaptive(env, transform=transform)
    result = env.service.readiness(env.user, env.goal)
    assert not result.ready and result.code in (
        "measurement_configuration_invalid",
        "measurement_coverage_invalid",
    )


def test_exclusions_and_coverage_exhaustion_do_not_fallback_or_publish(env):
    # Additional target can bind even when legacy minimum would already be met.
    targets = {str(env.skills[0]): 2, str(env.skills[1]): 1}
    install_adaptive(env, targets=targets)
    session = env.service.start(env.user, env.goal, uuid4())
    first = env.service.answer(env.user, session.id, session.current_item.item_id, "A", uuid4())
    row = env.repository.session(env.db, session.id)
    pool = env.repository.candidates(env.db, session.id)
    counts = {
        str(x["skill_id"]): x["answered_count"] for x in env.repository.states(env.db, session.id)
    }
    missing = next(k for k in targets if counts[k] < targets[k])
    # Withdrawal is irreversible in the isolated fixture; the accepted fence remains in use.
    for q in pool:
        if str(q["skill_id"]) == missing or str(q["question_version_id"]) == str(
            env.repository.issued(env.db, session.id)["question_version_id"]
        ):
            env.db.execute(
                "update app_private.question_versions set retired_at=clock_timestamp() where id=%s",
                (q["question_version_id"],),
            )
    result = env.service.next_item(env.user, session.id, uuid4())
    assert result.status == "COMPLETED" and result.stop_reason == "COVERAGE_LIMIT"
    assert not result.result_available and all(x.theta_hat is None for x in result.results)
    assert row["status"] == "ACTIVE" and first.answered_count == 1


def test_question_exclusions_reduce_readiness_without_relaxing_eligibility(env):
    def exclusions(s):
        s["assessment_service"]["adaptive_selection"]["excluded_questions"] = [
            str(q) for q, _ in env.questions
        ]

    install_adaptive(env, transform=exclusions)
    assert env.service.readiness(env.user, env.goal).code == "candidate_pool_insufficient"


def test_tampered_snapshot_fingerprint_is_rejected(env):
    install_adaptive(env)
    session = env.service.start(env.user, env.goal, uuid4())
    # Invariant triggers must prohibit configuration drift, even for privileged fixture SQL.
    row = env.repository.session(env.db, session.id)
    raw = deepcopy(row["scope_snapshot"])
    raw["policy"]["adaptive_selection"]["weights"]["alpha"] = 0.9
    with pytest.raises(Exception):
        env.db.execute(
            "update app_private.assessments set scope_snapshot=%s where id=%s",
            (Jsonb(raw), session.id),
        )
    assert env.service.get(env.user, session.id) == session


def exercise_multi_framework(e):
    from test_diagnosis_content_scope import multiple_frameworks

    f = multiple_frameworks(e)

    def scopes(settings):
        coverage = settings["assessment_service"]["adaptive_selection"]["coverage"]
        for framework in (f.fb, f.fc):
            skills = e.db.execute(
                "select skill_id from app_private.framework_skills where framework_id=%s",
                (framework,),
            ).fetchall()
            coverage.append(
                {
                    "framework_id": str(framework),
                    "framework_version": 1,
                    "targets": {str(row["skill_id"]): 1 for row in skills},
                }
            )

    install_adaptive(e, transform=scopes)
    for user, goal, expected in (
        (e.user, e.goal, {"SYNTHETIC-private-a", "SYNTHETIC-shared"}),
        (f.ub, f.gb, {"SYNTHETIC-private-b", "SYNTHETIC-shared"}),
        (f.uc, f.gc, set()),
    ):
        assert e.service.readiness(user, goal).ready
        s = e.service.start(user, goal, uuid4())
        trace = e.repository.issued(e.db, s.id)["selection_trace"]
        assert trace["method"] == "GACAT_V1" and set(trace["model_fingerprints"]) == expected
        scope = e.repository.session(e.db, s.id)["scope_snapshot"]
        assert scope["config_id"] == str(e.config)
        assert set(scope["knowledge_diagnosis"]["active_model_ids"]) == expected
        if not expected:
            assert (
                trace["components"]["G"] == 0
                and trace["missing_diagnosis_reason"] == "NO_APPLICABLE_MODEL"
            )
        after = e.service.answer(user, s.id, s.current_item.item_id, "B", uuid4())
        assert e.service.get(user, s.id).answered_count == after.answered_count == 1
        e.service.transition(user, s.id, "cancel", uuid4())


def test_gacat_distinct_shared_and_unmodelled_framework_activation(env):
    exercise_multi_framework(env)
