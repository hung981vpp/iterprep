"""Operator command application; deliberately unavailable through Admin HTTP/JWT."""

from uuid import UUID

from psycopg.types.json import Jsonb

from .crypto import ControlError, sha
from .policies import SignedPolicy


class PolicyOperator:
    def __init__(self, database, environment, trust, keys):
        self.database, self.environment, self.trust, self.keys = database, environment, trust, keys

    def run(self, command, epoch, operation_id, payload):
        allowed = {
            "REGISTER_SECURITY",
            "REGISTER_BUDGET",
            "HEAD_SECURITY",
            "HEAD_BUDGET",
            "REVOKE_SECURITY",
            "REVOKE_BUDGET",
            "REWRAP",
        }
        if (
            command not in allowed
            or type(epoch) is not int
            or epoch < 0
            or not isinstance(operation_id, UUID)
        ):
            raise ControlError("invalid_operator_command", 422)
        with self.database.transaction(None) as c:
            original_request = {
                "command": command,
                "environment": self.environment,
                "expected_epoch": epoch,
                "payload": payload,
            }
            digest = sha(original_request)
            prior = c.execute(
                "select app_private.ai_operator_read('RECEIPT',%s) as p", (str(operation_id),)
            ).fetchone()["p"]
            if prior:
                if prior["request_hash"] != digest:
                    raise ControlError("operator_idempotency_conflict")
                return prior["result"]
            # Fence before reading mutable policy states / wrapper CAS.
            c.execute("select pg_advisory_xact_lock(247,9)")
            if command.startswith("REGISTER"):
                signed = SignedPolicy.model_validate(payload)
                document = self.trust.verify(signed)
                if document.kind != command.removeprefix("REGISTER_"):
                    raise ControlError("policy_kind_mismatch", 422)
            elif command == "REWRAP":
                if set(payload) != {"id"}:
                    raise ControlError("invalid_operator_command", 422)
                wrapper = c.execute(
                    "select app_private.ai_operator_read('WRAPPER',%s) as w", (payload["id"],)
                ).fetchone()["w"]
                if not wrapper:
                    raise ControlError("credential_not_found", 404)
                payload = {
                    "id": payload["id"],
                    "expected_wrapped_dek": wrapper["wrapped_dek"],
                    **self.keys.rewrap(wrapper),
                }
            else:
                if set(payload) != {"id"}:
                    raise ControlError("invalid_operator_command", 422)
                row = c.execute(
                    "select app_private.ai_operator_read(%s,%s) as p",
                    ("SECURITY" if command.endswith("SECURITY") else "BUDGET", payload["id"]),
                ).fetchone()["p"]
                # Revocation remains possible after signature/key expiry; activation cannot.
                if command.startswith("HEAD"):
                    self.trust.check_row(row)
            return c.execute(
                "select app_private.ai_operator_command(%s,%s,%s,%s,%s,%s) as result",
                (command, self.environment, epoch, operation_id, digest, Jsonb(payload)),
            ).fetchone()["result"]
