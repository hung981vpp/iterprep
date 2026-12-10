"""Run one bounded owner-scoped AI job. Never provision credentials or auto-start a daemon."""

import argparse
import sys
from pathlib import Path
from uuid import UUID

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
from app.agents.provider import OpenAIProvider  # noqa: E402
from app.agents.service import AIService  # noqa: E402
from app.core.database import ModuleDatabase  # noqa: E402
from app.core.settings import Settings  # noqa: E402


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--owner", type=UUID, required=True)
    parser.add_argument("--allow-live-provider-cost", action="store_true")
    args = parser.parse_args()
    if not args.allow_live_provider_cost:
        parser.error("Explicit live-provider budget authorization flag required")
    settings = Settings()
    if (
        not settings.agents_database_url.get_secret_value()
        or not settings.openai_api_key.get_secret_value()
    ):
        parser.error("Dedicated database login and provider configuration required")
    db = ModuleDatabase(settings.agents_database_url.get_secret_value(), role="tn_agents")
    db.open()
    try:
        result = AIService(
            db, OpenAIProvider(settings.openai_api_key.get_secret_value())
        ).work_once(args.owner)
        print("NO_JOB" if result is None else result.status)
    finally:
        db.close()


if __name__ == "__main__":
    main()
