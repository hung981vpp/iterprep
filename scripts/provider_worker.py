"""Explicit A3 worker/maintenance entrypoint; no daemon is started by the API."""

import argparse
import signal
import sys
from pathlib import Path
from threading import Event

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
from app.agents.provider_configuration.crypto import ControlError, Keyrings  # noqa: E402
from app.agents.provider_configuration.policies import PolicyTrust  # noqa: E402
from app.agents.provider_runtime.resolver import ProviderResolver  # noqa: E402
from app.agents.provider_runtime.worker import ProviderScheduler, ProviderTestWorker  # noqa: E402
from app.core.database import DatabaseUnavailable, ModuleDatabase  # noqa: E402
from app.core.settings import Settings  # noqa: E402


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--maintenance-only", action="store_true")
    parser.add_argument("--loop", action="store_true")
    parser.add_argument("--allow-live-provider-cost", action="store_true")
    parser.add_argument("--batch-size", type=int, default=20)
    parser.add_argument("--concurrency", type=int, default=2)
    parser.add_argument("--poll-seconds", type=float, default=2.0)
    args = parser.parse_args()
    if not args.maintenance_only and not args.allow_live_provider_cost:
        parser.error("Execution requires explicit live-provider budget authorization")
    settings = Settings()
    if not settings.provider_worker_database_url.get_secret_value():
        parser.error("Dedicated provider-worker login required")
    if not args.maintenance_only and (
        not settings.ai_keyring_directory or not settings.ai_policy_trust_directory
    ):
        parser.error("Separate operator key/trust mounts required")
    db = ModuleDatabase(
        settings.provider_worker_database_url.get_secret_value(), role="tn_provider_admin_worker"
    )
    resolver = ProviderResolver(
        Keyrings(settings.ai_keyring_directory),
        PolicyTrust(settings.ai_policy_trust_directory, settings.ai_configuration_environment),
    )
    worker = ProviderTestWorker(
        db,
        resolver,
        settings.ai_configuration_environment,
        allow_live=args.allow_live_provider_cost,
    )
    scheduler = ProviderScheduler(
        worker,
        batch_size=args.batch_size,
        concurrency=args.concurrency,
        poll_seconds=args.poll_seconds,
    )
    stop = Event()
    for name in ("SIGINT", "SIGTERM"):
        signal.signal(getattr(signal, name), lambda *_: stop.set())
    try:
        db.open()
        if args.maintenance_only:
            while not stop.is_set():
                print({"cleaned": worker.maintain(args.batch_size)})
                if not args.loop:
                    break
                stop.wait(args.poll_seconds)
        elif args.loop:
            scheduler.run(stop)
        else:
            print(scheduler.tick(stop))
    except (ControlError, DatabaseUnavailable) as error:
        print(getattr(error, "code", "provider_worker_unavailable"), file=sys.stderr)
        return 1
    finally:
        db.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
