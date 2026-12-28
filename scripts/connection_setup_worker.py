"""Explicit connection coordinator. Consumes existing grants; never signs or issues them."""

import argparse
import signal
import sys
from pathlib import Path
from threading import Event

from dotenv import dotenv_values

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
from app.agents.provider_configuration.crypto import ControlError, Keyrings
from app.agents.provider_configuration.policies import PolicyTrust
from app.agents.provider_configuration.service import ConfigurationService
from app.agents.provider_configuration.setup import ConnectionSetupWorker
from app.agents.provider_runtime.resolver import ProviderResolver
from app.agents.provider_runtime.worker import ProviderTestWorker
from app.core.database import DatabaseUnavailable, ModuleDatabase


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", required=True, type=Path)
    parser.add_argument("--allow-live-provider-cost", action="store_true")
    parser.add_argument("--loop", action="store_true")
    args = parser.parse_args()
    if not args.allow_live_provider_cost:
        parser.error("Explicit live-provider cost authorization required")
    config = dotenv_values(args.config, interpolate=False)
    required = (
        "AI_CONFIGURATION_ENVIRONMENT",
        "AI_KEYRING_DIRECTORY",
        "AI_POLICY_TRUST_DIRECTORY",
        "OPERATIONS_DATABASE_URL",
        "AI_POLICY_OPERATOR_DATABASE_URL",
        "PROVIDER_WORKER_DATABASE_URL",
    )
    if any(not config.get(k) for k in required):
        parser.error("Dedicated server configuration is incomplete")
    # The API never loads this file. This process needs no private signing key.
    env = config["AI_CONFIGURATION_ENVIRONMENT"]
    keys = Keyrings(config["AI_KEYRING_DIRECTORY"])
    trust = PolicyTrust(config["AI_POLICY_TRUST_DIRECTORY"], env)
    databases = [
        ModuleDatabase(config[k], role=role, max_size=1)
        for k, role in (
            ("OPERATIONS_DATABASE_URL", "tn_operations"),
            ("AI_POLICY_OPERATOR_DATABASE_URL", "tn_ai_policy_operator"),
            ("PROVIDER_WORKER_DATABASE_URL", "tn_provider_admin_worker"),
        )
    ]
    ops, operator, provider = databases
    service = ConfigurationService(ops, env, keys, trust)
    probes = ProviderTestWorker(
        provider, ProviderResolver(keys, trust), env, allow_live=True, lease_seconds=120
    )
    coordinator = ConnectionSetupWorker(operator, service, probes)
    stop = Event()
    for name in ("SIGINT", "SIGTERM"):
        signal.signal(getattr(signal, name), lambda *_: stop.set())
    try:
        for db in databases:
            db.open()
        while not stop.is_set():
            result = coordinator.work_once()
            if result:
                # No job payloads, credentials, signed documents or raw errors in logs.
                print(
                    {k: result.get(k) for k in ("status", "phase", "result_code")},
                    flush=True,
                )
            if not args.loop:
                break
            stop.wait(2)
    except (ControlError, DatabaseUnavailable):
        print("setup_worker_unavailable", file=sys.stderr)
        return 1
    finally:
        for db in reversed(databases):
            db.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
