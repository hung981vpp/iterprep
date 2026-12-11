"""Signed A2 policy command, not a daemon. No provider calls or implicit .env loading."""

import argparse
import json
import os
import sys
from pathlib import Path
from uuid import UUID

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend"))


def main():
    from app.agents.provider_configuration.crypto import ControlError, Keyrings
    from app.agents.provider_configuration.operator import PolicyOperator
    from app.agents.provider_configuration.policies import PolicyTrust
    from app.core.database import DatabaseUnavailable, ModuleDatabase

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "command",
        choices=[
            "REGISTER_SECURITY",
            "REGISTER_BUDGET",
            "HEAD_SECURITY",
            "HEAD_BUDGET",
            "REVOKE_SECURITY",
            "REVOKE_BUDGET",
            "REWRAP",
        ],
    )
    parser.add_argument(
        "--payload",
        type=Path,
        required=True,
        help="Signed policy JSON or nonsecret id JSON",
    )
    parser.add_argument("--environment", required=True)
    parser.add_argument("--expected-epoch", type=int, required=True)
    parser.add_argument("--operation-id", type=UUID, required=True)
    args = parser.parse_args()
    db = None
    try:
        from urllib.parse import parse_qs, urlsplit

        dsn = os.environ.get("AI_POLICY_OPERATOR_DATABASE_URL", "")
        url = urlsplit(dsn)
        if (
            url.scheme not in ("postgres", "postgresql")
            or not url.hostname
            or (url.username or "").split(".")[0] != "tn_ai_policy_operator_api"
            or parse_qs(url.query).get("sslmode") != ["verify-full"]
        ):
            raise ControlError("restricted_operator_database_required", 503)
        if args.payload.stat().st_size > 65536:
            raise ControlError("invalid_operator_payload", 422)
        payload = json.loads(args.payload.read_bytes())
        db = ModuleDatabase(dsn, role="tn_ai_policy_operator", max_size=1)
        db.open()
        result = PolicyOperator(
            db,
            args.environment,
            PolicyTrust(os.environ.get("AI_POLICY_TRUST_DIRECTORY", ""), args.environment),
            Keyrings(os.environ.get("AI_KEYRING_DIRECTORY", "")),
        ).run(args.command, args.expected_epoch, args.operation_id, payload)
        print(json.dumps(result, sort_keys=True))
        return 0
    except (ControlError, DatabaseUnavailable, OSError, ValueError, KeyError):
        # Do not print exception bodies/arguments, DSNs or payloads.
        print("Operator command failed; no secret details emitted.", file=sys.stderr)
        return 1
    finally:
        if db is not None:
            db.close()


if __name__ == "__main__":
    raise SystemExit(main())
