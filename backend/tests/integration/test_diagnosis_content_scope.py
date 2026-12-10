"""Final-review regressions: attested content and explicit cross-framework applicability."""

from copy import deepcopy
from types import SimpleNamespace
from uuid import uuid4

import pytest
from assessment_fixture import add_synthetic_questions, build_fixture
from diagnosis_fixture import install_diagnosis, knowledge_rows
from pg_support import Bridge, Database
from psycopg.types.json import Jsonb

from app.assessment.repository import AssessmentError, digest
from app.diagnosis.engine import DiagnosisModel, expected_information_gain, initialize
from app.diagnosis.runtime import ModelApplication, ModelBundle, pinned_bundle
from app.questions.repository import QuestionRepository
from app.questions.schemas import QuestionCreate, QuestionUpdate, ReviewRequest
from research.simulation.diagnosis_synthetic import synthetic_model


@pytest.fixture
def env():
    db = Bridge()
    try:
        yield build_fixture(db, lambda db: Database(db, "tn_assessment"))
    finally:
        db.close()


def publish_settings(e, settings):
    cfg = e.db.execute(
        """insert into app_private.assessment_configs
        (version,algorithm_version,scale_key,measurement_mode,settings,created_by)
        select max(version)+1,%s,'synthetic-test-scale','CALIBRATED',%s,%s
        from app_private.assessment_configs returning id""",
        (settings["assessment_service"]["engine_version"], Jsonb(settings), e.expert),
    ).fetchone()["id"]
    e.db.execute("update app_private.assessment_configs set status='PUBLISHED' where id=%s", (cfg,))
    e.config, e.settings = cfg, settings
    return cfg


def mutable_question(e, capability=None):
    repo = QuestionRepository(capability or Database(e.db, "tn_content"))
    body = QuestionCreate(
        family_key=uuid4(),
        skill_id=e.skills[0],
        level="FRESHER",
        technologies=["python"],
        stem="SYNTHETIC mutable stem before review",
        options=[{"id": "A", "text": "SYNTHETIC alpha"}, {"id": "B", "text": "SYNTHETIC beta"}],
        correct_option="A",
        explanation="SYNTHETIC test only",
        references=[
            {
                "reference_url": "https://example.invalid/fixture",
                "title": "SYNTHETIC",
                "license_note": "SYNTHETIC TEST ONLY",
            }
        ],
    )
    return repo, body, repo.create(e.expert, body, uuid4())


def approve(e, repo, q):
    submitted = repo.submit(e.expert, q.id, q.revision, uuid4())
    return repo.review(
        e.expert,
        q.id,
        ReviewRequest(
            expected_revision=submitted.revision,
            decision="APPROVE",
            reason="SYNTHETIC TEST ONLY",
            rubric={"key_confirmed": True, "source_checked": True, "family_checked": True},
        ),
        uuid4(),
    )


@pytest.mark.parametrize("edit", ["stem", "options", "stem_and_options"])
@pytest.mark.parametrize("revised", [False, True])
def test_old_validated_likelihood_cannot_bind_changed_content_with_same_question_ids(
    env, edit, revised
):
    e = env
    repo, body, q = mutable_question(e)
    if revised:
        submitted = repo.submit(e.expert, q.id, q.revision, uuid4())
        q = repo.review(
            e.expert,
            q.id,
            ReviewRequest(
                expected_revision=submitted.revision,
                decision="REVISE",
                reason="SYNTHETIC revise",
                rubric={},
            ),
            uuid4(),
        )
    old_hash = q.content_hash
    changes = {}
    if edit in ("stem", "stem_and_options"):
        changes["stem"] = "SYNTHETIC changed stem, same identity"
    if edit in ("options", "stem_and_options"):
        changes["options"] = [
            {"id": "A", "text": "SYNTHETIC changed alpha"},
            {"id": "B", "text": "SYNTHETIC changed beta"},
        ]
    edited = repo.update(
        e.expert,
        q.id,
        QuestionUpdate(
            **(
                body.model_dump(exclude={"family_key"})
                | changes
                | {"expected_revision": q.revision}
            )
        ),
        uuid4(),
    )
    assert edited.id == q.id and edited.family_key == q.family_key
    assert [o.id for o in edited.options] == [o.id for o in q.options]
    assert edited.content_hash != old_hash
    approved = approve(e, repo, edited)
    assert approved.review_status == "APPROVED" and approved.validation_status == "VALID"

    def stale(raw):
        if raw["skill_id"] == str(e.skills[0]):
            mapping = next(
                mapping
                for mapping in raw["questions"]
                if mapping["question_version_id"] == str(q.id)
            )
            mapping["content_hash"] = old_hash

    bundle = install_diagnosis(e, transform=stale)
    before = bundle.to_dict()
    with pytest.raises(AssessmentError, match="diagnosis_configuration_invalid"):
        e.service.start(e.user, e.goal, uuid4())
    assert bundle.to_dict() == before
    assert (
        next(
            mapping
            for m in bundle.models
            for mapping in m.questions
            if mapping.question_version_id == str(q.id)
        ).content_hash
        == old_hash
    )
    assert e.db.scalar("select count(*) as id from app_private.assessments") == 0


def test_no_automatic_hash_backfill_and_candidate_mapping_is_not_activated_likelihood():
    raw = synthetic_model().to_dict()
    raw["questions"][0].pop("content_hash")
    with pytest.raises(ValueError):
        DiagnosisModel.from_dict(raw)
    raw["questions"][0]["content_hash"] = None
    with pytest.raises(ValueError, match="Validated mapping"):
        DiagnosisModel.from_dict(raw)
    raw["questions"][0]["validation_status"] = "CANDIDATE"
    candidate = DiagnosisModel.from_dict(raw)
    assert candidate.questions[0].content_hash is None
    assert (
        expected_information_gain(
            candidate,
            initialize(candidate, "candidate"),
            candidate.questions[0].question_version_id,
        )
        == 0
    )
    old = candidate.to_dict()
    old["schema_version"] = 1
    with pytest.raises(ValueError):
        DiagnosisModel.from_dict(old)


def test_content_attestation_is_inside_fingerprint_and_preserved_when_retired(env):
    e = env
    bundle = install_diagnosis(e)
    s = e.service.start(e.user, e.goal, uuid4())
    scope = e.repository.session(e.db, s.id)["scope_snapshot"]
    active = pinned_bundle(scope, allow_test=True)
    raw = active.models[0].to_dict()
    original = raw["questions"][0]["content_hash"]
    raw["questions"][0]["content_hash"] = "f" * 64
    assert DiagnosisModel.from_dict(raw).fingerprint != active.models[0].fingerprint
    question = active.models[0].questions[0]
    e.db.execute(
        "update app_private.question_versions set retired_at=now() where id=%s",
        (question.question_version_id,),
    )
    assert e.service.get(e.user, s.id).id == s.id
    assert (
        e.repository.session(e.db, s.id)["scope_snapshot"]["knowledge_diagnosis"]
        == scope["knowledge_diagnosis"]
    )
    assert pinned_bundle(scope, allow_test=True).models[0].questions[0].content_hash == original
    assert bundle.pin(scope) == scope["knowledge_diagnosis"]


def add_framework(e, role, skills):
    identifier = e.db.execute(
        """insert into app_private.frameworks
        (career_role_id,level,technology,version,created_by)
        select id,'FRESHER','python',1,%s from app_private.career_roles
        where code=%s returning id""",
        (e.expert, role),
    ).fetchone()["id"]
    for skill in skills:
        e.db.execute(
            "insert into app_private.framework_skills values(%s,%s,%s,0,true)",
            (identifier, skill, 1 / len(skills)),
        )
    e.db.execute(
        """update app_private.frameworks set status='PUBLISHED',approved_by=%s,
        approval_note='SYNTHETIC TEST ONLY' where id=%s""",
        (e.expert, identifier),
    )
    user = uuid4()
    e.db.execute(
        "insert into auth.users(id,raw_user_meta_data) values(%s,%s)",
        (user, Jsonb({"name": "SYNTHETIC framework learner"})),
    )
    goal = e.db.execute(
        "insert into app_private.learner_goals(user_id,framework_id) values(%s,%s) returning id",
        (user, identifier),
    ).fetchone()["id"]
    return identifier, user, goal


def multiple_frameworks(e):
    a, shared = e.skills
    b = e.db.execute(
        "insert into app_private.skills(code,name) "
        "values('synthetic_private_b','SYNTHETIC B') returning id"
    ).fetchone()["id"]
    c = e.db.execute(
        "insert into app_private.skills(code,name) "
        "values('synthetic_no_model','SYNTHETIC C') returning id"
    ).fetchone()["id"]
    fb, ub, gb = add_framework(e, "frontend_developer", [b, shared])
    fc, uc, gc = add_framework(e, "fullstack_developer", [c])
    add_synthetic_questions(e.db, [b, shared], e.expert)
    add_synthetic_questions(e.db, [c, c], e.expert)
    settings = deepcopy(e.settings)
    for f in (fb, fc):
        settings["framework_scale_links"].append(
            {
                "framework_id": str(f),
                "framework_version": 1,
                "link_version": 1,
                "scale_key": "synthetic-test-scale",
                "evidence_ref": "SYNTHETIC scale fit",
            }
        )
    rows = e.db.execute(
        "select id,skill_id,family_key,content_hash from app_private.question_versions order by id"
    ).fetchall()
    models = []
    applications = []
    for skill, label, frameworks in [
        (a, "private-a", [e.framework]),
        (b, "private-b", [fb]),
        (shared, "shared", [e.framework, fb]),
    ]:
        qs = [q for q in rows if str(q["skill_id"]) == str(skill)]
        model = synthetic_model(
            model_id="SYNTHETIC-" + label,
            skill_id=str(skill),
            scope_id="local-scope",
            question_ids=[str(q["id"]) for q in qs],
            family_ids=[str(q["family_key"]) for q in qs],
            content_hashes=[q["content_hash"] for q in qs],
        )
        models.append(model)
        for f in frameworks:
            applications.append(
                ModelApplication(
                    model_id=model.model_id,
                    framework_id=str(f),
                    framework_version=1,
                    scale_link_version=1,
                    evidence_ref="SYNTHETIC fit " + label + " to " + str(f),
                )
            )
    bundle = ModelBundle(
        schema_version=2,
        engine_version=models[0].engine_version,
        models=tuple(models),
        applications=tuple(applications),
    )
    settings["knowledge_diagnosis"] = bundle.to_dict()
    publish_settings(e, settings)
    return SimpleNamespace(bundle=bundle, fb=fb, fc=fc, ub=ub, uc=uc, gb=gb, gc=gc, shared=shared)


def test_one_latest_config_supports_distinct_shared_and_no_model_frameworks(env):
    e = env
    f = multiple_frameworks(e)
    assert e.repository.config(e.db)["id"] == e.config
    for user, goal, framework, expected in [
        (e.user, e.goal, e.framework, {"SYNTHETIC-private-a", "SYNTHETIC-shared"}),
        (f.ub, f.gb, f.fb, {"SYNTHETIC-private-b", "SYNTHETIC-shared"}),
        (f.uc, f.gc, f.fc, set()),
    ]:
        assert e.service.readiness(user, goal).ready
        s = e.service.start(user, goal, uuid4())
        scope = e.repository.session(e.db, s.id)["scope_snapshot"]
        pin = scope["knowledge_diagnosis"]
        assert scope["config_id"] == str(e.config) and pin["config_id"] == str(e.config)
        assert pin["framework_id"] == str(framework)
        assert set(pin["active_model_ids"]) == expected
        assert {m.model_id for m in pinned_bundle(scope, allow_test=True).models} == expected
        assert pin["source_bundle_fingerprint"] == f.bundle.fingerprint
        s = e.service.answer(user, s.id, s.current_item.item_id, "B", uuid4())
        assert s.answered_count == 1
        all_states = [
            st
            for info in knowledge_rows(e, s.id).values()
            for st in info["knowledge_diagnosis"]["states"]
        ]
        assert {st["model_id"] for st in all_states} == expected
        assert e.service.get(user, s.id).answered_count == 1
        if not expected:
            assert all(
                not info["knowledge_diagnosis"]["states"]
                for info in knowledge_rows(e, s.id).values()
            )
            while s.status == "ACTIVE":
                s = e.service.answer(user, s.id, s.current_item.item_id, "A", uuid4())
            assert s.status == "COMPLETED"
        else:
            e.service.transition(user, s.id, "cancel", uuid4())


@pytest.mark.parametrize(
    "case",
    [
        "wrong_skill",
        "wrong_version",
        "wrong_link",
        "unknown_model",
        "missing_application",
        "bad_hash",
        "bad_likelihood",
        "missing_provenance",
        "ambiguous_scope",
    ],
)
def test_nonapplicable_broken_model_is_not_silently_filtered_for_other_framework(env, case):
    e = env
    f = multiple_frameworks(e)
    settings = deepcopy(e.settings)
    raw = settings["knowledge_diagnosis"]
    private = next(m for m in raw["models"] if m["model_id"] == "SYNTHETIC-private-b")
    application = next(a for a in raw["applications"] if a["model_id"] == private["model_id"])
    if case == "wrong_skill":
        private["skill_id"] = str(e.skills[0])
    if case == "wrong_version":
        application["framework_version"] = 2
    if case == "wrong_link":
        application["scale_link_version"] = 2
    if case == "unknown_model":
        application["model_id"] = "unknown"
    if case == "missing_application":
        raw["applications"] = [
            a for a in raw["applications"] if a["model_id"] != private["model_id"]
        ]
    if case == "bad_hash":
        private["questions"][0]["content_hash"] = "f" * 64
    if case == "bad_likelihood":
        private["questions"][0]["likelihoods"][0]["present"] = [0.7, 0.7]
    if case == "missing_provenance":
        application.pop("evidence_ref")
    if case == "ambiguous_scope":
        clone = deepcopy(private)
        clone["model_id"] = "SYNTHETIC-ambiguous-private-b"
        raw["models"].append(clone)
        raw["applications"].append(dict(application, model_id=clone["model_id"]))
    publish_settings(e, settings)
    # The selected framework has NO applicable model. A corrupt global bundle is still an error.
    with pytest.raises(AssessmentError, match="diagnosis_configuration_invalid"):
        e.service.start(f.uc, f.gc, uuid4())
    assert e.repository.config(e.db)["id"] == e.config  # No fallback to an older config.


@pytest.mark.parametrize(
    "field",
    [
        "framework_id",
        "framework_version",
        "active_model_ids",
        "source_bundle_fingerprint",
        "fingerprints",
        "config_version",
    ],
)
def test_restore_rechecks_exact_framework_activation_even_if_snapshot_is_rehashed(env, field):
    e = env
    multiple_frameworks(e)
    s = e.service.start(e.user, e.goal, uuid4())
    row = deepcopy(e.repository.session(e.db, s.id))
    scope = row["scope_snapshot"]
    pin = scope["knowledge_diagnosis"]
    if field == "framework_id":
        pin[field] = str(uuid4())
    elif field in ("framework_version", "config_version"):
        pin[field] += 1
    elif field in ("active_model_ids", "fingerprints"):
        pin[field] = []
    else:
        pin[field] = "0" * 64
    scope["measurement_hash"] = digest({k: v for k, v in scope.items() if k != "measurement_hash"})
    with pytest.raises(AssessmentError, match="diagnosis_state_invalid"):
        e.service._restore(e.db, row)
    assert e.service.get(e.user, s.id).answered_count == 0


def test_restore_cannot_reassign_activation_to_a_different_framework_goal(env):
    e = env
    f = multiple_frameworks(e)
    s = e.service.start(e.user, e.goal, uuid4())
    row = deepcopy(e.repository.session(e.db, s.id))
    scope = row["scope_snapshot"]
    scope["framework_id"] = str(f.fb)
    # Keep the independent Phase 5 scale attestation internally consistent so this
    # test reaches the new immutable-goal guard, rather than failing an earlier gate.
    scope["target_scale_link"] = next(
        link
        for link in scope["measurement_settings"]["framework_scale_links"]
        if link["framework_id"] == str(f.fb)
    )
    scope["knowledge_diagnosis"] = f.bundle.pin(scope)
    scope["measurement_hash"] = digest({k: v for k, v in scope.items() if k != "measurement_hash"})
    with pytest.raises(AssessmentError, match="diagnosis_state_invalid"):
        e.service._restore(e.db, row)
    assert e.service.get(e.user, s.id).answered_count == 0
