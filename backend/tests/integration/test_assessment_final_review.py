"""Only synthetic fixtures in disposable databases; no production config or calibration."""

from copy import deepcopy
from uuid import uuid4

import psycopg
import pytest
from assessment_fixture import build_fixture
from pg_support import Bridge, Database
from psycopg.types.json import Jsonb

from app.assessment.configuration import ExplicitEAPConfig
from app.assessment.repository import AssessmentError, digest


@pytest.fixture
def make_env():
    opened = []

    def create(**options):
        db = Bridge()
        opened.append(db)
        return build_fixture(db, lambda db: Database(db, "tn_assessment"), **options)

    yield create
    for db in opened:
        db.close()


def complete(e, session):
    while session.status == "ACTIVE":
        session = e.service.answer(
            e.user,
            session.id,
            session.current_item.item_id,
            "A" if session.answered_count % 2 == 0 else "B",
            uuid4(),
        )
    return session


def next_config(e, settings, scale="synthetic-test-scale"):
    return e.db.execute(
        """insert into app_private.assessment_configs
        (version,algorithm_version,scale_key,measurement_mode,settings,created_by)
        select max(version)+1,%s,%s,'CALIBRATED',%s,%s from app_private.assessment_configs
        returning id""",
        (e.settings["assessment_service"]["engine_version"], scale, Jsonb(settings), e.expert),
    ).fetchone()["id"]


def publish_config(e, identifier):
    e.db.execute(
        "update app_private.assessment_configs set status='PUBLISHED' where id=%s", (identifier,)
    )


def test_positive_publication_requires_all_real_service_gates_in_isolated_fixture(make_env):
    e = make_env(publication_fixture=True)
    session = e.service.start(e.user, e.goal, uuid4())
    final = complete(e, session)
    assert final.status == "COMPLETED" and final.result_available
    assert {r.status for r in final.results} == {"MET", "BELOW"}
    assert all(
        r.theta_hat is not None and r.posterior_sd is not None and r.evidence_count == 1
        for r in final.results
    )
    row = e.repository.session(e.db, session.id)
    assert row["scope_snapshot"]["target_scale_link"] == e.settings["framework_scale_links"][0]
    assert all(
        not s["diagnosis_state"]["boundary"]["warning"]
        for s in e.repository.states(e.db, session.id)
    )
    assert e.service.get(e.user, session.id) == final.model_copy(update={"accepted_item_id": None})


@pytest.mark.parametrize(
    "case", ["missing", "wrong_scale", "wrong_version", "unknown_framework", "duplicate"]
)
def test_config_publication_rejects_missing_or_incompatible_scale_links(make_env, case):
    e = make_env()
    settings = deepcopy(e.settings)
    link = settings["framework_scale_links"][0]
    if case == "missing":
        settings.pop("framework_scale_links")
    if case == "wrong_scale":
        link["scale_key"] = "different-test-scale"
    if case == "wrong_version":
        link["framework_version"] = 2
    if case == "unknown_framework":
        link["framework_id"] = str(uuid4())
    if case == "duplicate":
        settings["framework_scale_links"].append(deepcopy(link))
    cfg = next_config(e, settings)
    with pytest.raises(psycopg.errors.CheckViolation):
        publish_config(e, cfg)
    assert e.repository.config(e.db)["id"] == e.config


def test_config_version_pins_scale_attestation_and_prior_session(make_env):
    e = make_env()
    session = e.service.start(e.user, e.goal, uuid4())
    settings = deepcopy(e.settings)
    settings["framework_scale_links"][0]["link_version"] = 2
    settings["framework_scale_links"][0]["evidence_ref"] = "SYNTHETIC TEST ONLY revision 2"
    cfg = next_config(e, settings)
    publish_config(e, cfg)
    old = e.repository.session(e.db, session.id)["scope_snapshot"]
    assert old["config_version"] == 1 and old["target_scale_link"]["link_version"] == 1
    assert e.service.get(e.user, session.id).current_item == session.current_item
    e.service.transition(e.user, session.id, "cancel", uuid4())
    newer = e.service.start(e.user, e.goal, uuid4())
    scope = e.repository.session(e.db, newer.id)["scope_snapshot"]
    assert scope["config_version"] == 2 and scope["target_scale_link"]["link_version"] == 2
    assert scope["config_id"] == str(cfg)


@pytest.mark.parametrize("case", ["missing", "wrong_scale", "wrong_version"])
def test_legacy_unlinked_or_mismatched_config_fails_start_without_fallback(
    make_env, monkeypatch, case
):
    e = make_env(publication_fixture=True)
    cfg = deepcopy(e.repository.config(e.db))
    if case == "missing":
        cfg["settings"].pop("framework_scale_links")
    elif case == "wrong_scale":
        cfg["settings"]["framework_scale_links"][0]["scale_key"] = "other"
    else:
        cfg["settings"]["framework_scale_links"][0]["framework_version"] = 2
    # Model a pre-migration published configuration without altering real frozen records.
    monkeypatch.setattr(e.repository, "config", lambda c: cfg)
    with pytest.raises(AssessmentError, match="measurement_scale_link_invalid"):
        e.service.start(e.user, e.goal, uuid4())
    assert e.db.scalar("select count(*) as id from app_private.assessments") == 0


@pytest.mark.parametrize("field", list(ExplicitEAPConfig.model_fields))
def test_every_eap_field_is_required_at_start_and_restore(make_env, monkeypatch, field):
    e = make_env()
    session = e.service.start(e.user, e.goal, uuid4())
    cfg = deepcopy(e.repository.config(e.db))
    cfg["settings"]["assessment_service"]["eap"].pop(field)
    with monkeypatch.context() as patch:
        patch.setattr(e.repository, "config", lambda c: cfg)
        with pytest.raises(AssessmentError, match="measurement_configuration_invalid"):
            e.service._prepare(e.db, e.user, e.goal)
    row = deepcopy(e.repository.session(e.db, session.id))
    scope = row["scope_snapshot"]
    scope["policy"]["eap"].pop(field)
    scope["measurement_hash"] = digest({k: v for k, v in scope.items() if k != "measurement_hash"})
    with pytest.raises(AssessmentError, match="measurement_state_invalid"):
        e.service._restore(e.db, row)
    assert e.service.get(e.user, session.id).answered_count == 0


@pytest.mark.parametrize(
    "field,value",
    [
        ("grid_step", 0),
        ("prior_sd", float("nan")),
        ("quadrature", "default"),
        ("scale_key", "wrong-scale"),
        ("grid_min", True),
        ("unexpected", 1),
    ],
)
def test_invalid_or_mismatched_explicit_eap_rejected_on_start_and_restore(
    make_env, monkeypatch, field, value
):
    e = make_env()
    session = e.service.start(e.user, e.goal, uuid4())
    row = deepcopy(e.repository.session(e.db, session.id))
    scope = row["scope_snapshot"]
    scope["policy"]["eap"][field] = value
    cfg = deepcopy(e.repository.config(e.db))
    cfg["settings"]["assessment_service"]["eap"][field] = value
    with monkeypatch.context() as patch:
        patch.setattr(e.repository, "config", lambda c: cfg)
        with pytest.raises(AssessmentError, match="measurement_configuration_invalid"):
            e.service._prepare(e.db, e.user, e.goal)
    # NaN cannot be hashed as valid JSON, so validate directly at the policy boundary instead.
    if field == "prior_sd":
        from app.assessment.configuration import MeasurementPolicy

        with pytest.raises(ValueError):
            MeasurementPolicy.model_validate(scope["policy"])
        return
    scope["measurement_hash"] = digest({k: v for k, v in scope.items() if k != "measurement_hash"})
    with pytest.raises(AssessmentError, match="measurement_state_invalid"):
        e.service._restore(e.db, row)


def test_no_publication_with_insufficient_evidence_even_when_other_gates_hold(make_env):
    e = make_env(publication_fixture=True)
    s = e.service.start(e.user, e.goal, uuid4())
    s = e.service.answer(e.user, s.id, s.current_item.item_id, "A", uuid4())
    answered = e.repository.answered_question_ids(e.db, s.id)
    e.db.execute(
        "update app_private.question_versions set retired_at=now() where id<>%s",
        (next(iter(answered)),),
    )
    final = e.service.next_item(e.user, s.id, uuid4())
    assert final.status == "COMPLETED" and final.answered_count == 1
    assert not final.result_available and all(r.theta_hat is None for r in final.results)


@pytest.mark.parametrize("target", ["question", "parameter"])
def test_previously_answered_withdrawn_evidence_blocks_publication(make_env, target):
    e = make_env(publication_fixture=True)
    s = e.service.start(e.user, e.goal, uuid4())
    issued = e.repository.issued(e.db, s.id)
    q = next(
        q
        for q in e.repository.candidates(e.db, s.id)
        if q["question_version_id"] == issued["question_version_id"]
    )
    s = e.service.answer(e.user, s.id, s.current_item.item_id, "A", uuid4())
    table, identifier = (
        ("question_versions", q["question_version_id"])
        if target == "question"
        else ("question_parameters", q["parameter_id"])
    )
    e.db.execute(f"update app_private.{table} set retired_at=now() where id=%s", (identifier,))
    final = complete(e, s)
    assert final.answered_count == 2 and not final.result_available
    assert all(r.status == "INSUFFICIENT" and r.theta_hat is None for r in final.results)


def test_boundary_warning_alone_blocks_otherwise_sufficient_publication(make_env):
    from app.assessment.service import AssessmentService

    e = make_env(publication_fixture=True)
    boundary = deepcopy(e.settings["assessment_service"]["boundary"])
    boundary["mass_threshold"] = 1e-12
    settings = deepcopy(e.settings)
    settings["assessment_service"]["boundary"] = boundary
    cfg = next_config(e, settings)
    publish_config(e, cfg)
    final = complete(e, e.service.start(e.user, e.goal, uuid4()))
    assert final.answered_count == 4 and not final.result_available
    assert all(r.status == "INSUFFICIENT" and r.theta_hat is None for r in final.results)
    row = e.repository.session(e.db, final.id)
    _, policy, states, infos = e.service._restore(e.db, row)
    assert all(info["boundary"]["warning"] for info in infos.values())
    clear = deepcopy(infos)
    for info in clear.values():
        info["boundary"]["warning"] = False
    assert AssessmentService._sufficient(policy, states, clear)


def test_parameter_kind_alone_cannot_publish_as_calibrated_result(make_env):
    e = make_env(
        publication_fixture=True,
        parameter_kind="PROVISIONAL",
        measurement_mode="EXPLORATORY",
        policy_changes={"parameter_kind": "PROVISIONAL"},
    )
    final = complete(e, e.service.start(e.user, e.goal, uuid4()))
    assert final.answered_count == 2 and not final.result_available
    assert all(r.theta_hat is None for r in final.results)


def test_policy_not_accepted_fails_before_start(make_env):
    e = make_env(publication_fixture=True)
    settings = deepcopy(e.settings)
    settings["assessment_service"]["boundary"]["accepted"] = False
    cfg = next_config(e, settings)
    publish_config(e, cfg)
    with pytest.raises(AssessmentError, match="measurement_configuration_invalid"):
        e.service.start(e.user, e.goal, uuid4())
    assert e.db.scalar("select count(*) as id from app_private.assessments") == 0


@pytest.mark.parametrize("case", ["config_version", "scale_link", "policy_copy"])
def test_restore_rejects_incompatible_configuration_even_with_rehashed_snapshot(make_env, case):
    e = make_env(publication_fixture=True)
    session = e.service.start(e.user, e.goal, uuid4())
    row = deepcopy(e.repository.session(e.db, session.id))
    scope = row["scope_snapshot"]
    if case == "config_version":
        scope["config_version"] += 1
    elif case == "scale_link":
        scope["target_scale_link"]["scale_key"] = "other-scale"
    else:
        scope["measurement_settings"]["assessment_service"]["eap"].pop("prior_mean")
    scope["measurement_hash"] = digest({k: v for k, v in scope.items() if k != "measurement_hash"})
    with pytest.raises(AssessmentError, match="measurement_state_invalid"):
        e.service._restore(e.db, row)
    assert not e.service.get(e.user, session.id).result_available
