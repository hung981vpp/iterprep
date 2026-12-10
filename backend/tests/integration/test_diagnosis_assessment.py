"""Diagnosis integration: exact IDs, atomic transactions, old snapshots, no learner leaks."""

import json
from copy import deepcopy
from uuid import uuid4

import pytest
from assessment_fixture import build_fixture
from diagnosis_fixture import install_diagnosis, knowledge_rows
from pg_support import Bridge, Database
from psycopg.types.json import Jsonb

from app.assessment.repository import AssessmentError
from app.assessment.service import AssessmentService
from app.diagnosis import runtime


@pytest.fixture
def env():
    db = Bridge()
    try:
        yield build_fixture(db, lambda db: Database(db, "tn_assessment"))
    finally:
        db.close()


def step(e, s, option="B", key=None):
    return e.service.answer(e.user, s.id, s.current_item.item_id, option, key or uuid4())


def test_answer_is_atomic_primary_skill_only_replay_safe_and_internal(env):
    e = env
    bundle = install_diagnosis(e)
    s = e.service.start(e.user, e.goal, uuid4())
    row = e.repository.session(e.db, s.id)
    assert row["scope_snapshot"]["knowledge_diagnosis"] == bundle.pin(row["scope_snapshot"])
    before = knowledge_rows(e, s.id)
    primary = str(s.current_item.skill_id)
    key = uuid4()
    after = step(e, s, key=key)
    assert e.service.answer(e.user, s.id, s.current_item.item_id, "B", key) == after
    rows = knowledge_rows(e, s.id)
    for skill, info in rows.items():
        if skill != primary:
            assert info == before[skill]
    component = rows[primary]["knowledge_diagnosis"]["states"][0]
    assert component["context_id"] == str(s.id) and component["observation_count"] == 1
    assert component["hypotheses"][0]["evidence_count"] == 1
    import math

    assert math.exp(component["hypotheses"][0]["log_probabilities"][0]) == pytest.approx(
        0.6, abs=1e-12
    )
    assert (
        rows[primary]["posterior"]["answered_count"]
        == rows[primary]["boundary"]["answered_count"]
        == 1
    )
    assert (
        AssessmentService(e.repository, allow_test_configs=True).get(e.user, s.id).answered_count
        == 1
    )
    details = e.db.execute(
        "select details from app_private.audit_events where action='assessment.answer'"
    ).fetchone()["details"]
    assert details["diagnosis_outcomes"][0]["reason"] == "UPDATED"
    receipt = e.db.execute(
        "select response_meta from app_private.request_receipts where operation='assessment.answer'"
    ).fetchone()["response_meta"]
    safe = json.dumps(receipt)
    for private in (
        "knowledge_diagnosis",
        "hypotheses",
        "present",
        "likelihoods",
        "distractor_tags",
        "correct_option",
        "explanation",
        "model_fingerprint",
    ):
        assert '"' + private + '"' not in safe
    with pytest.raises(AssessmentError, match="idempotency_conflict"):
        e.service.answer(e.user, s.id, s.current_item.item_id, "A", key)
    assert knowledge_rows(e, s.id) == rows


@pytest.mark.parametrize(
    "case,reason",
    [
        ("mapping", "MISSING_MAPPING"),
        ("likelihood", "MISSING_LIKELIHOOD"),
        ("no_model", "NO_MODEL_FOR_SKILL"),
    ],
)
def test_missing_models_are_explicit_skips_without_distorting_rasch(env, case, reason):
    e = env
    options = {"missing_mapping": case == "mapping", "missing_likelihood": case == "likelihood"}
    if case == "no_model":
        options["omit_skill"] = min(e.skills, key=str)
    install_diagnosis(e, **options)
    s = e.service.start(e.user, e.goal, uuid4())
    primary = str(s.current_item.skill_id)
    result = step(e, s)
    info = knowledge_rows(e, s.id)[primary]
    assert result.answered_count == 1 and info["posterior"]["answered_count"] == 1
    kd = info["knowledge_diagnosis"]
    assert kd["last_outcomes"][0]["reason"] == reason
    assert all(h["evidence_count"] == 0 for state in kd["states"] for h in state["hypotheses"])
    assert e.service.get(e.user, s.id).answered_count == 1
    audit = e.db.execute(
        "select details from app_private.audit_events where action='assessment.answer'"
    ).fetchone()["details"]
    assert audit["diagnosis_outcomes"][0]["reason"] == reason


@pytest.mark.parametrize("failure", ["engine", "audit", "zero_probability"])
def test_diagnosis_failures_rollback_answer_rasch_diagnosis_exposure_receipt_and_audit(
    env, monkeypatch, failure
):
    e = env
    install_diagnosis(e, zero_prediction=failure == "zero_probability")
    s = e.service.start(e.user, e.goal, uuid4())
    before = knowledge_rows(e, s.id)
    tables = ("request_receipts", "audit_events", "question_exposures")
    counts = {t: e.db.scalar(f"select count(*) as id from app_private.{t}") for t in tables}
    if failure == "engine":

        def broken(*args, **kwargs):
            raise ArithmeticError("SYNTHETIC execution failure")

        monkeypatch.setattr(runtime, "answer_skill", broken)
    if failure == "audit":
        e.db.fail_audit = True
    try:
        if failure == "audit":
            with pytest.raises(Exception):
                step(e, s)
        else:
            with pytest.raises(AssessmentError, match="diagnosis_update_failed"):
                step(e, s)
    finally:
        e.db.fail_audit = False
    assert knowledge_rows(e, s.id) == before
    assert e.repository.issued(e.db, s.id)["state"] == "ISSUED"
    assert e.service.get(e.user, s.id).answered_count == 0
    assert all(
        e.db.scalar(f"select count(*) as id from app_private.{t}") == counts[t] for t in tables
    )


def test_legacy_snapshot_stays_legacy_after_diagnosis_config_is_published(env):
    e = env
    s = e.service.start(e.user, e.goal, uuid4())
    before = knowledge_rows(e, s.id)
    assert all(set(info) == {"posterior", "boundary"} for info in before.values())
    install_diagnosis(e)
    assert e.service.get(e.user, s.id).current_item == s.current_item
    after = step(e, s)
    assert after.answered_count == 1
    assert all("knowledge_diagnosis" not in info for info in knowledge_rows(e, s.id).values())
    scope = e.repository.session(e.db, s.id)["scope_snapshot"]
    assert "knowledge_diagnosis" not in scope
    assert e.db.execute(
        "select details from app_private.audit_events where action='assessment.answer'"
    ).fetchone()["details"]["diagnosis_outcomes"] == [{"reason": "NOT_CONFIGURED"}]


def test_model_versions_pinned_per_session_and_no_cross_learner_state(env):
    e = env
    first = install_diagnosis(e, prior=0.2)
    s = e.service.start(e.user, e.goal, uuid4())
    newer = install_diagnosis(e, prior=0.8)
    after = step(e, s)
    import math

    info = knowledge_rows(e, s.id)[str(s.current_item.skill_id)]
    assert math.exp(
        info["knowledge_diagnosis"]["states"][0]["hypotheses"][0]["log_probabilities"][0]
    ) == pytest.approx(0.6)
    assert e.repository.session(e.db, s.id)["scope_snapshot"]["knowledge_diagnosis"] == first.pin(
        e.repository.session(e.db, s.id)["scope_snapshot"]
    )
    goal = e.db.execute(
        "insert into app_private.learner_goals(user_id,framework_id) values(%s,%s) returning id",
        (e.other, e.framework),
    ).fetchone()["id"]
    other = e.service.start(e.other, goal, uuid4())
    assert e.repository.session(e.db, other.id)["scope_snapshot"][
        "knowledge_diagnosis"
    ] == newer.pin(e.repository.session(e.db, other.id)["scope_snapshot"])
    assert all(
        state["observation_count"] == 0
        for i in knowledge_rows(e, other.id).values()
        for state in i["knowledge_diagnosis"]["states"]
    )
    assert after.answered_count == 1
    with pytest.raises(AssessmentError, match="assessment_not_found"):
        e.service.get(e.other, s.id)


def test_selected_option_id_not_model_or_display_position(env, monkeypatch):
    e = env
    install_diagnosis(e, reverse_options=True)
    original = e.repository.issue

    def shuffled(c, identifier, q, now, trace):
        return original(c, identifier, dict(q, options=list(reversed(q["options"]))), now, trace)

    monkeypatch.setattr(e.repository, "issue", shuffled)
    s = e.service.start(e.user, e.goal, uuid4())
    assert s.current_item.options[0].id == "B"
    step(e, s, "B")
    import math

    state = knowledge_rows(e, s.id)[str(s.current_item.skill_id)]["knowledge_diagnosis"]["states"][
        0
    ]
    assert state["observations"][0]["evidence"]["option_id"] == "B"
    assert math.exp(state["hypotheses"][0]["log_probabilities"][0]) == pytest.approx(0.6)


def test_corrupt_activated_state_fails_closed_instead_of_becoming_a_missing_model(env):
    e = env
    install_diagnosis(e)
    s = e.service.start(e.user, e.goal, uuid4())
    after = step(e, s)
    skill = str(s.current_item.skill_id)
    info = deepcopy(knowledge_rows(e, s.id)[skill])
    info["knowledge_diagnosis"]["states"][0]["model_fingerprint"] = "0" * 64
    e.db.execute(
        "update app_private.assessment_skill_states set diagnosis_state=%s "
        "where assessment_id=%s and skill_id=%s",
        (Jsonb(info), s.id, skill),
    )
    with pytest.raises(AssessmentError, match="diagnosis_state_invalid"):
        e.service.get(e.user, s.id)
    with pytest.raises(AssessmentError, match="diagnosis_state_invalid"):
        step(e, after)
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.assessment_items where state='ANSWERED'"
        )
        == 1
    )


@pytest.mark.parametrize("case", ["option", "family", "skill", "candidate", "research"])
def test_invalid_or_unvalidated_activated_models_rejected_before_start(env, case):
    e = env

    def transform(raw):
        if case == "option":
            raw["questions"][0]["option_ids"] = ["wrong-1", "wrong-2"]
        if case == "family":
            raw["questions"][0]["family_id"] = str(uuid4())
        if case == "skill":
            raw["skill_id"] = str(uuid4())
        if case == "candidate":
            raw["validation_status"] = "CANDIDATE"
        if case == "research":
            raw["data_scope"] = "RESEARCH"
            raw["policy"]["data_scope"] = "RESEARCH"

    install_diagnosis(e, transform=transform)
    with pytest.raises(AssessmentError, match="diagnosis_configuration_invalid"):
        e.service.start(e.user, e.goal, uuid4())
    assert e.db.scalar("select count(*) as id from app_private.assessments") == 0


def test_completion_preserves_ability_guards_and_does_not_release_internal_diagnosis(env):
    e = env
    install_diagnosis(e)
    s = e.service.start(e.user, e.goal, uuid4())
    while s.status == "ACTIVE":
        s = step(e, s)
    assert (
        s.status == "COMPLETED" and not s.result_available
    )  # TEST ability config still cannot publish.
    rows = e.db.execute("select diagnosis_snapshot from app_private.skill_results").fetchall()
    assert len(rows) == 2
    for row in rows:
        snapshot = row["diagnosis_snapshot"]
        assert not snapshot["publication_eligible"]
        internal = snapshot["knowledge_diagnosis"]
        assert internal["learner_projection"] == "NOT_IMPLEMENTED"
        assert internal["models"][0]["hypotheses"][0]["status"] == "LIKELY"
        assert not internal["models"][0]["hypotheses"][0]["publication_eligible"]
    assert "knowledge_diagnosis" not in json.dumps(s.model_dump(mode="json"))


def test_missing_evidence_policy_is_not_invented(env):
    e = env
    install_diagnosis(e, policy_absent=True)
    s = e.service.start(e.user, e.goal, uuid4())
    while s.status == "ACTIVE":
        s = step(e, s)
    results = e.db.execute("select diagnosis_snapshot from app_private.skill_results").fetchall()
    assert all(
        row["diagnosis_snapshot"]["knowledge_diagnosis"]["models"][0]["hypotheses"][0]["status"]
        == "INSUFFICIENT"
        for row in results
    )


def test_same_numeric_configuration_cannot_hide_synthetic_provenance_in_runtime(env):
    e = env

    def transform(raw):
        raw["data_scope"] = "OPERATIONAL"
        raw["policy"]["data_scope"] = "OPERATIONAL"

    install_diagnosis(e, transform=transform)
    from app.diagnosis.runtime import bundle_from_settings

    with pytest.raises(ValueError, match="Synthetic provenance"):
        bundle_from_settings(e.settings, allow_test=False)


def test_validated_internal_diagnosis_still_requires_measurement_publication_gates(env):
    e = env

    def transform(raw):
        raw["data_scope"] = "OPERATIONAL"
        raw["policy"].update(
            data_scope="OPERATIONAL",
            accepted=True,
            validation_status="VALIDATED",
            likely_threshold=0.5,
            qualified_threshold=0.5,
        )

    install_diagnosis(e, transform=transform)
    s = e.service.start(e.user, e.goal, uuid4())
    while s.status == "ACTIVE":
        s = step(e, s)
    assert not s.result_available
    for row in e.db.execute("select diagnosis_snapshot from app_private.skill_results").fetchall():
        h = row["diagnosis_snapshot"]["knowledge_diagnosis"]["models"][0]["hypotheses"][0]
        assert not h["publication_eligible"] and h["status"] == "INSUFFICIENT"
