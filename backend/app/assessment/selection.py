"""Shared hard eligibility and replaceable legacy/adaptive selector contracts."""

from collections.abc import Sequence
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from app.assessment.adaptive import AdaptivePolicy, Context, Decision


class Selector(Protocol):
    def select(self, candidates: Sequence[dict], counts: dict[str, int]) -> dict | None: ...


class AdaptiveSelector(Protocol):
    def select(
        self, candidates: Sequence[dict], context: "Context", policy: "AdaptivePolicy"
    ) -> "Decision": ...


class RoundRobinUUID:
    """Fewest answered primary skill, then skill/question UUID. No GACAT or theta scoring."""

    def select(self, candidates, counts):
        return min(
            candidates,
            key=lambda q: (
                counts[str(q["skill_id"])],
                str(q["skill_id"]),
                str(q["question_version_id"]),
            ),
            default=None,
        )


def eligible(
    q,
    parameter,
    *,
    skill_ids,
    level,
    technology,
    scale_key,
    parameter_kind,
    now,
    exposed_families,
    measurement_mode="CALIBRATED",
):
    exploratory = measurement_mode == "EXPLORATORY" and parameter_kind == "PROVISIONAL"
    return (
        measurement_mode in {"CALIBRATED", "EXPLORATORY"}
        and (measurement_mode != "CALIBRATED" or parameter_kind == "CALIBRATED")
        and str(q["skill_id"]) in skill_ids
        and q["level"] == level
        and technology in q["technologies"]
        and str(q["family_key"]) not in exposed_families
        and q["retired_at"] is None
        and q["review_status"] == "APPROVED"
        and q["validation_status"] == "VALID"
        and (q["data_scope"] == "OPERATIONAL" or (exploratory and q["data_scope"] == "RESEARCH"))
        and parameter["activated_at"] is not None
        and parameter["activated_at"] <= now
        and parameter["retired_at"] is None
        and parameter["scale_key"] == scale_key
        and parameter["kind"] == parameter_kind
        and (q["origin"] != "AI" or parameter["kind"] == "CALIBRATED" or exploratory)
    )
