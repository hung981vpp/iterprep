"""SYNTHETIC complete backend loop; no external provider or real expert approvals."""

from types import SimpleNamespace
from uuid import uuid4

from ai_fixture import chunks, question, setup_ai, source

from app.learning.practice import PracticeService
from app.learning.service import LearningService
from app.questions.repository import QuestionRepository
from app.questions.schemas import PracticeReleaseRequest, ReviewRequest


def setup_learning(db, factory, base=None):
    e = setup_ai(db, factory, base=base)
    learning_db = factory(db, "tn_learning")
    content_db = factory(db, "tn_content")
    learning = LearningService(learning_db, e.ai, allow_test=True)
    learning.practice = PracticeService(learning)
    source(e)
    return SimpleNamespace(
        **vars(e),
        learning=learning,
        learning_db=learning_db,
        content_db=content_db,
        questions_api=QuestionRepository(content_db),
    )


def plan_output(e):
    refs = chunks(e)
    return {
        "schema_version": 1,
        "summary": "SYNTHETIC sourced plan; not a production recommendation.",
        "tasks": [
            {
                "skill_id": str(e.skills[0]),
                "task_type": "STUDY",
                "title": "Read owned source",
                "content": "Read the supplied synthetic explanation.",
                "reason": "Verified fixture gap; no real learner inference.",
                "completion_criteria": "Acknowledge reading the supplied material.",
                "source_ids": [refs[0]["chunk_id"]],
            },
            {
                "skill_id": str(e.skills[0]),
                "task_type": "PRACTICE",
                "title": "Practice encapsulation",
                "content": "Practice with independently reviewed synthetic questions.",
                "reason": "Practice is not measurement.",
                "completion_criteria": "Explain encapsulation",
                "source_ids": [refs[0]["chunk_id"]],
            },
        ],
    }


def make_plan(e):
    e.provider.outputs = [plan_output(e)]
    job = e.learning.request_plan(e.user, e.goal, e.assessment, uuid4())
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    return e.learning.materialize(e.user, job.id, uuid4())


def confirmed_plan(e):
    plan = make_plan(e)
    return e.learning.transition(e.user, plan["id"], "confirm", uuid4())


def release(e, identifier):
    q = e.questions_api.get(e.expert, identifier)
    submitted = e.questions_api.submit(e.expert, identifier, q.revision, uuid4())
    approved = e.questions_api.review(
        e.expert,
        identifier,
        ReviewRequest(
            expected_revision=submitted.revision,
            decision="APPROVE",
            reason="SYNTHETIC isolated expert fixture only",
            rubric={"key_confirmed": True, "source_checked": True, "family_checked": True},
        ),
        uuid4(),
    )
    return e.questions_api.release_practice(
        e.expert,
        identifier,
        PracticeReleaseRequest(
            expected_revision=approved.revision,
            expected_content_hash=approved.content_hash,
            reason="SYNTHETIC exact-content semantic review; no production approval",
            rubric={
                "key_confirmed": True,
                "source_checked": True,
                "family_checked": True,
                "semantic_correctness_confirmed": True,
                "grounding_checked": True,
                "distractors_checked": True,
                "relevance": 4,
                "clarity": 4,
                "distractor_quality": 4,
            },
        ),
        uuid4(),
    )


def generated_practice(e, plan, *, release_candidate=True):
    task = next(t for t in plan["tasks"] if t["task_type"] == "PRACTICE")
    value = question(e, chunks(e), stem=f"SYNTHETIC learning practice {uuid4()}")
    value["knowledge_objective"] = task["completion_criteria"]
    e.provider.outputs = [value]
    job = e.learning.request_generation(e.user, task["id"], "STANDARD", uuid4())
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    if release_candidate:
        release(e, job.id)
    return job, task
