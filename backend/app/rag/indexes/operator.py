"""Separate operator-only semantic provenance registration; never an Admin JWT command."""

from uuid import UUID

from psycopg.types.json import Jsonb

from app.agents.provider_configuration.crypto import ControlError, sha
from app.core.database import DatabaseUnavailable

from .contracts import Equivalence, SpaceContract


class IndexOperator:
    def __init__(self, database, environment):
        self.db, self.environment = database, environment

    def run(self, command, payload, epoch, operation_id):
        if command not in ("REGISTER_SPACE", "ATTEST_EQUIVALENCE", "REVOKE_EQUIVALENCE"):
            raise ValueError("Invalid index operator command")
        if type(epoch) is not int or epoch < 0 or not isinstance(operation_id, UUID):
            raise ValueError("Explicit operation and epoch required")
        if command == "REGISTER_SPACE":
            SpaceContract.model_validate(payload["contract"])
            if set(payload) != {"id", "provider", "model", "contract"}:
                raise ValueError("Invalid space registration")
        elif command == "ATTEST_EQUIVALENCE":
            Equivalence.model_validate_json(__import__("json").dumps(payload["body"]))
        digest = sha(
            {
                "command": command,
                "environment": self.environment,
                "payload": payload,
                "epoch": epoch,
            }
        )
        try:
            with self.db.transaction(None) as c:
                return c.execute(
                    "select app_private.rag_operator(%s,%s) as result",
                    (
                        command,
                        Jsonb(
                            {
                                **payload,
                                "environment": self.environment,
                                "expected_epoch": epoch,
                                "operation_id": str(operation_id),
                                "request_hash": digest,
                            }
                        ),
                    ),
                ).fetchone()["result"]
        except DatabaseUnavailable:
            raise ControlError("index_operator_failed") from None
