"""Disposable SYNTHETIC API for Pixel acceptance. No real Auth, AI, Cloud, R2 or learner data.

Run only from a developer checkout: requires tests/integration fixtures. Never
installed in the backend container, never selected by production settings.
"""

import argparse
import asyncio
import datetime as dt
import json
import sys
from pathlib import Path
from uuid import UUID, uuid4

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "backend"), str(ROOT / "backend/tests/integration")]

from ai_fixture import chunks, question  # noqa: E402
from learning_fixture import plan_output, setup_learning  # noqa: E402
from pg_support import Bridge, Database  # noqa: E402

from app.content.repository import CareerRepository  # noqa: E402
from app.core.settings import Settings  # noqa: E402
from app.factory import create_app  # noqa: E402
from app.identity.principal import Principal  # noqa: E402
from app.identity.repository import PostgresAccountRepository  # noqa: E402
from app.identity.token_verifier import InvalidAccessToken  # noqa: E402


class FixtureSettings(Settings):
    @classmethod
    def settings_customise_sources(
        cls,
        settings_cls,
        init_settings,
        env_settings,
        dotenv_settings,
        file_secret_settings,
    ):
        return (init_settings,)


def create_fixture_app(output):
    if output.exists():
        raise FileExistsError("Use a new evidence directory; never reset M1/M2 or previous runs")
    output.mkdir(parents=True)
    db = Bridge()
    try:
        e = setup_learning(db, lambda d, role="tn_assessment": Database(d, role))
    except Exception:
        db.close()
        raise
    config = FixtureSettings(
        _env_file=None,
        app_name="IterPrep SYNTHETIC learning acceptance",
        database_url="",
        learning_database_url="",
        content_database_url="",
        assessment_database_url="",
        agents_database_url="",
        rag_database_url="",
        operations_database_url="",
        openai_api_key="",
        supabase_url="",
        r2_endpoint="",
    )
    app = create_app(config)
    app.state.learning_service = e.learning
    app.state.assessment_service = e.service
    app.state.ai_service = e.ai
    app.state.question_repository = e.questions_api
    app.state.career_repository = CareerRepository(e.learning_db)
    app.state.account_repository = PostgresAccountRepository(Database(db, "tn_identity"))
    tokens = {
        "SYNTHETIC-M3-" + str(e.user): e.user,
        "SYNTHETIC-EXPERT-" + str(e.expert): e.expert,
    }

    class FixtureVerifier:
        def verify(self, token):
            if token not in tokens:
                raise InvalidAccessToken()
            return Principal(tokens[token], UUID(int=1), None, "SYNTHETIC ONLY", None)

    app.state.token_verifier = FixtureVerifier()
    lock = asyncio.Lock()

    @app.middleware("http")
    async def isolated_requests(request, call_next):
        # The existing stdio PGlite test adapter is serial, not a concurrency test.
        async with lock:
            path = request.url.path
            payload = (
                await request.json()
                if request.method == "POST"
                and request.headers.get("content-type", "").startswith("application/json")
                else {}
            )
            response = await call_next(request)
            if (
                request.method == "POST"
                and response.status_code == 202
                and (
                    path.endswith(("/learning-plan-jobs", "/adjustments", "/practice-generations"))
                )
            ):
                if path.endswith("/practice-generations"):
                    active = e.learning.active(e.user, e.goal)
                    task = next(t for t in active["tasks"] if str(t["id"]) == path.split("/")[-2])
                    value = question(e, chunks(e), stem="SYNTHETIC Pixel practice " + str(uuid4()))
                    value["knowledge_objective"] = task["completion_criteria"]
                    value["difficulty_hint"] = payload.get("difficulty", "STANDARD")
                    e.provider.outputs = [value]
                else:
                    e.provider.outputs = [plan_output(e)]
                done = e.ai.work_once(e.user)
                if done is not None:
                    with (output / "worker.jsonl").open("a", encoding="utf8") as f:
                        f.write(
                            json.dumps(
                                {
                                    "id": done.id,
                                    "status": done.status,
                                    "label": "FAKE_PROVIDER/SYNTHETIC",
                                }
                            )
                            + "\n"
                        )
            with (output / "requests.jsonl").open("a", encoding="utf8") as f:
                f.write(
                    json.dumps(
                        {
                            "at": dt.datetime.now(dt.UTC).isoformat(),
                            "method": request.method,
                            "path": path,
                            "status": response.status_code,
                            "label": "SYNTHETIC / PGLITE",
                        }
                    )
                    + "\n"
                )
            response.headers["X-IterPrep-Fixture"] = "SYNTHETIC-ONLY"
            return response

    (output / "mobile.json").write_text(
        json.dumps(
            {
                "FIXTURE_API_URL": "http://127.0.0.1:8018/v1/",
                "FIXTURE_USER_ID": str(e.user),
                "FIXTURE_TOKEN": next(k for k, v in tokens.items() if v == e.user),
                "FIXTURE_GOAL_ID": str(e.goal),
            },
            indent=2,
        ),
        encoding="utf8",
    )
    (output / "operator.json").write_text(
        json.dumps(
            {
                "expert_token": next(k for k, v in tokens.items() if v == e.expert),
                "assessment_id": str(e.assessment),
                "framework_id": str(e.framework),
                "goal_id": str(e.goal),
                "label": "DISPOSABLE_SYNTHETIC_NOT_REAL_LEARNER_OR_LIVE_AI",
            },
            indent=2,
        ),
        encoding="utf8",
    )
    app.state.fixture_database = db
    print(
        "SYNTHETIC API ready on loopback:8018; fake provider only; M1/M2 untouched",
        flush=True,
    )
    return app


if __name__ == "__main__":
    import uvicorn

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--synthetic-only", action="store_true", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    application = create_fixture_app(args.output)
    try:
        uvicorn.run(application, host="127.0.0.1", port=8018, access_log=False)
    finally:
        application.state.fixture_database.close()
