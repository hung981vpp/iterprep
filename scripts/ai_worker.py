"""Bounded owner worker or scheduled queue processing; never auto-started by the API."""

import argparse
import signal
import sys
from pathlib import Path
from threading import Event
from uuid import UUID

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
from app.agents.provider import OpenAIProvider  # noqa: E402
from app.agents.provider_configuration.crypto import Keyrings  # noqa: E402
from app.agents.provider_configuration.policies import PolicyTrust  # noqa: E402
from app.agents.provider_runtime.resolver import ProviderResolver  # noqa: E402
from app.agents.service import AIService  # noqa: E402
from app.agents.worker import SYSTEM_ACTOR, Scheduler  # noqa: E402
from app.core.database import ModuleDatabase  # noqa: E402
from app.core.settings import Settings  # noqa: E402
from app.rag.indexes.runtime import ManagedAdmission  # noqa: E402


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--owner", type=UUID)
    mode.add_argument("--scheduler", action="store_true")
    mode.add_argument("--maintenance-only", action="store_true")
    parser.add_argument("--loop", action="store_true", help="Explicitly run until SIGINT/SIGTERM")
    parser.add_argument("--batch-size", type=int, default=20)
    parser.add_argument("--concurrency", type=int, default=2)
    parser.add_argument("--poll-seconds", type=float, default=2.0)
    parser.add_argument("--allow-live-provider-cost", action="store_true")
    args = parser.parse_args()
    settings = Settings()
    if not args.maintenance_only and not args.allow_live_provider_cost:
        parser.error("Explicit live-provider budget authorization flag required")
    if args.loop and not args.scheduler:
        parser.error("--loop requires --scheduler")
    databases = []
    try:
        maintenance = None
        if args.scheduler or args.maintenance_only:
            if not settings.maintenance_database_url.get_secret_value():
                parser.error("Dedicated restricted maintenance login required")
            maintenance = ModuleDatabase(
                settings.maintenance_database_url.get_secret_value(), role="tn_ai_maintenance"
            )
            maintenance.open()
            databases.append(maintenance)
        if args.maintenance_only:
            for function in ("maintain_ai_jobs", "maintain_ingestion"):
                with maintenance.transaction(SYSTEM_ACTOR) as c:
                    result = c.execute(
                        f"select app_private.{function}(%s) as count", (args.batch_size,)
                    ).fetchone()
                print(function, result["count"])
            return
        if not settings.agents_database_url.get_secret_value():
            parser.error("Dedicated agents login required")
        db = ModuleDatabase(settings.agents_database_url.get_secret_value(), role="tn_agents")
        db.open()
        databases.append(db)
        # Managed jobs retain exact pins/admission; ai-v1 requires an explicit legacy key.
        legacy_key = settings.openai_api_key.get_secret_value()
        legacy = OpenAIProvider(legacy_key) if legacy_key else None
        resolver = ProviderResolver(
            Keyrings(settings.ai_keyring_directory),
            PolicyTrust(settings.ai_policy_trust_directory, settings.ai_configuration_environment),
            legacy=legacy,
        )
        service = AIService(db, legacy, resolver=resolver)
        resolver.admission = ManagedAdmission(db, resolver, service)
        if args.owner:
            result = service.work_once(args.owner)
            print("NO_JOB" if result is None else result.status)
            return
        stop = Event()
        for name in ("SIGINT", "SIGTERM"):
            signal.signal(getattr(signal, name), lambda *_: stop.set())
        scheduler = Scheduler(
            maintenance,
            service,
            batch_size=args.batch_size,
            concurrency=args.concurrency,
            poll_seconds=args.poll_seconds,
        )
        if args.loop:
            scheduler.run(stop)
        else:
            print(scheduler.tick(stop))
    finally:
        for db in reversed(databases):
            db.close()


if __name__ == "__main__":
    main()
