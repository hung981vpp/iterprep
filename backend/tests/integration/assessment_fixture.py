"""Synthetic-only schema fixture shared by PGlite tests and optional native PostgreSQL tests."""

from types import SimpleNamespace
from uuid import uuid4

import numpy as np
from psycopg.types.json import Jsonb

from app.assessment.psychometrics import ENGINE_VERSION, EAPConfig, build_grid, initialize
from app.assessment.repository import AssessmentRepository
from app.assessment.service import AssessmentService


def build_fixture(
    db,
    database_factory,
    *,
    policy_changes=None,
    parameter_kind="CALIBRATED",
    parameter_scale="synthetic-test-scale",
    question_scope="OPERATIONAL",
    question_origin="EXPERT",
    measurement_mode="CALIBRATED",
    publication_fixture=False,
):
    learner, other, expert = uuid4(), uuid4(), uuid4()
    for user in (learner, other, expert):
        db.execute(
            "insert into auth.users(id,raw_user_meta_data) values(%s,%s)",
            (user, Jsonb({"name": "SYNTHETIC TEST ONLY"})),
        )
    db.execute(
        "insert into app_private.user_roles(user_id,role_code) values(%s,'expert')", (expert,)
    )
    db.execute("insert into app_private.technologies(code,name) values('python','Fixture Python')")
    skills = [
        db.execute(
            "insert into app_private.skills(code,name) values(%s,%s) returning id",
            ("fixture_" + str(i), "SYNTHETIC skill " + str(i)),
        ).fetchone()["id"]
        for i in range(2)
    ]
    framework = db.execute(
        """insert into app_private.frameworks
        (career_role_id,level,technology,version,created_by)
        select id,'FRESHER','python',1,%s from app_private.career_roles
        where code='backend_developer' returning id""",
        (expert,),
    ).fetchone()["id"]
    for skill in skills:
        db.execute(
            "insert into app_private.framework_skills values(%s,%s,.5,0,true)", (framework, skill)
        )
    db.execute(
        """update app_private.frameworks set status='PUBLISHED',published_at=now(),
        approved_by=%s,approval_note='SYNTHETIC fixture only'
        where id=%s""",
        (expert, framework),
    )
    goal = db.execute(
        "insert into app_private.learner_goals(user_id,framework_id) values(%s,%s) returning id",
        (learner, framework),
    ).fetchone()["id"]
    engine = EAPConfig(scale_key="synthetic-test-scale")
    policy = {
        "schema_version": 1,
        # Explicit positive-path fixture only; never installed outside disposable tests.
        "purpose": "OPERATIONAL" if publication_fixture else "TEST",
        "evidence_ref": "SYNTHETIC TEST ONLY",
        "engine_version": ENGINE_VERSION,
        "eap": engine.__dict__,
        "boundary": {
            "version": "synthetic-boundary-v1",
            "accepted": True,
            "evidence_ref": "SYNTHETIC TEST ONLY",
            "edge_band": 0.25,
            "mass_threshold": 0.95,
            "distance_threshold": 0.0,
            "credible_level": 0.8,
            "sticky": True,
        },
        "stop": {"min_total": 2, "max_total": 4, "min_per_skill": 1, "max_sd": 5.0},
        "selection": "ROUND_ROBIN_UUID_V1",
        "family_policy": "UNSEEN_EVER",
        "parameter_kind": "CALIBRATED",
        "session_seconds": 3600,
        "item_seconds": 600,
    }
    if policy_changes:
        policy.update(policy_changes)
    settings = {
        "method": "Rasch-EAP",
        "grid": build_grid(engine).tolist(),
        "prior": np.exp(initialize(engine).log_weights).tolist(),
        "thresholds": {},
        "weights": {str(skill): 0.5 for skill in skills},
        "exclusions": {},
        "policy_version": "TEST-ONLY",
        "min_items": policy["stop"]["min_total"],
        "max_items": policy["stop"]["max_total"],
        "approved_by": str(expert),
        "assessment_service": policy,
        "framework_scale_links": [
            {
                "framework_id": str(framework),
                "framework_version": 1,
                "link_version": 1,
                "scale_key": "synthetic-test-scale",
                "evidence_ref": "SYNTHETIC TEST ONLY",
            }
        ],
    }
    cfg = db.execute(
        """insert into app_private.assessment_configs
        (version,algorithm_version,scale_key,measurement_mode,settings,created_by)
        values(1,%s,'synthetic-test-scale',%s,%s,%s) returning id""",
        (ENGINE_VERSION, measurement_mode, Jsonb(settings), expert),
    ).fetchone()["id"]
    db.execute("update app_private.assessment_configs set status='PUBLISHED' where id=%s", (cfg,))
    questions = add_synthetic_questions(
        db,
        skills,
        expert,
        parameter_kind=parameter_kind,
        parameter_scale=parameter_scale,
        question_scope=question_scope,
        question_origin=question_origin,
    )
    db.execute("select set_config('request.jwt.claim.sub','',false)")
    database = database_factory(db)
    repository = AssessmentRepository(database)
    return SimpleNamespace(
        db=db,
        user=learner,
        other=other,
        expert=expert,
        skills=skills,
        framework=framework,
        goal=goal,
        config=cfg,
        questions=questions,
        settings=settings,
        engine=engine,
        repository=repository,
        service=AssessmentService(repository, allow_test_configs=True),
    )


def add_synthetic_questions(
    db,
    skills,
    expert,
    *,
    parameter_kind="CALIBRATED",
    parameter_scale="synthetic-test-scale",
    question_scope="OPERATIONAL",
    question_origin="EXPERT",
):
    """Guarded writes ONLY to disposable fixtures, never a research/production importer."""
    batch = None
    if question_origin == "AI":
        assert question_scope == "RESEARCH"
        batch = db.execute(
            """insert into app_private.question_import_batches
            (package_name,package_version,artifact_sha256,data_class,provenance,created_by)
            values(%s,'1',%s,'AI_AUTHORED_CANDIDATE',%s,%s) returning id""",
            (
                "SYNTHETIC-only-" + str(uuid4()),
                uuid4().hex + uuid4().hex,
                Jsonb({"fixture_only": True}),
                expert,
            ),
        ).fetchone()["id"]
    questions = []
    for i in range(8):
        q = db.execute(
            """insert into app_private.question_versions(version,family_key,skill_id,
            level,technologies,kind,origin,stem,options,correct_option,explanation,content_hash,created_by,data_scope,external_batch_id)
            values(1,%s,%s,'FRESHER',array['python'],'SINGLE_CHOICE',%s,%s,%s,'A',
            'SYNTHETIC explanation only',%s,%s,%s,%s) returning id""",
            (
                uuid4(),
                skills[i % 2],
                question_origin,
                "SYNTHETIC fixture question " + str(i),
                Jsonb([{"id": "A", "text": "Fixture alpha"}, {"id": "B", "text": "Fixture beta"}]),
                str(i) * 64,
                expert,
                question_scope,
                batch,
            ),
        ).fetchone()["id"]
        db.execute(
            """insert into app_private.question_sources(question_version_id,reference_url,
            title,license_note)
            values(%s,'https://example.invalid/fixture','Synthetic fixture','TEST ONLY')""",
            (q,),
        )
        db.execute(
            "update app_private.question_versions set review_status='IN_REVIEW' where id=%s", (q,)
        )
        db.execute("select set_config('request.jwt.claim.sub',%s,false)", (str(expert),))
        db.execute(
            """insert into app_private.question_reviews
            (question_version_id,reviewer_id,decision,reason,question_revision,rubric)
            select id,%s,'APPROVE','SYNTHETIC TEST ONLY',revision,%s
            from app_private.question_versions where id=%s""",
            (
                expert,
                Jsonb({"key_confirmed": True, "source_checked": True, "family_checked": True}),
                q,
            ),
        )
        parameter = db.execute(
            """insert into app_private.question_parameters
            (question_version_id,version,scale_key,b,kind,evidence_ref,activated_at)
            values(%s,1,%s,0,%s,'SYNTHETIC fixture only',now())
            returning id""",
            (q, parameter_scale, parameter_kind),
        ).fetchone()["id"]
        questions.append((q, parameter))
    db.execute("select set_config('request.jwt.claim.sub','',false)")
    return questions
