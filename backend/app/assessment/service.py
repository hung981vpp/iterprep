"""Transactional INITIAL/REASSESS orchestration; the accepted psychometric engine is reused."""

import json
from datetime import timedelta
from uuid import UUID

from app.assessment import adaptive
from app.assessment.boundary import diagnostics
from app.assessment.comparison import compare, compatible, snapshot_valid
from app.assessment.configuration import MeasurementPolicy, scale_binding, validate_settings
from app.assessment.psychometrics import (
    ENGINE_VERSION,
    PosteriorState,
    estimate,
    initialize,
    update,
)
from app.assessment.repository import AssessmentError, AssessmentRepository, digest, timestamp
from app.assessment.schemas import Readiness, Session
from app.assessment.selection import RoundRobinUUID, eligible
from app.diagnosis import runtime as knowledge
from app.diagnosis.engine import Evidence


def json_values(value):
    return json.loads(json.dumps(value, default=str, allow_nan=False))


class AssessmentService:
    def __init__(
        self,
        repository: AssessmentRepository,
        *,
        allow_test_configs=False,
        selector=None,
        exploratory=None,
    ):
        self.repo = repository
        # Test-only dependency injection: never an HTTP field or runtime environment switch.
        self.allow_test_configs = allow_test_configs
        self.selector = selector or RoundRobinUUID()
        self.exploratory = exploratory

    def _eligible(self, q, scope, policy, now, exposed):
        parameter = {
            "activated_at": timestamp(q["activated_at"]) if q["activated_at"] else None,
            "retired_at": q["parameter_retired_at"],
            "scale_key": q["scale_key"],
            "kind": q["parameter_kind"],
        }
        return (
            not policy.adaptive_selection or not policy.adaptive_selection.excludes(q)
        ) and eligible(
            q,
            parameter,
            skill_ids=set(scope["skills"]),
            level=scope["level"],
            technology=scope["technology"],
            scale_key=scope["scale_key"],
            parameter_kind=policy.parameter_kind,
            measurement_mode=scope.get("measurement_mode", "CALIBRATED"),
            now=now,
            exposed_families=exposed,
        )

    def _diagnosis_bundle(self, c, scope):
        bundle = knowledge.bundle_from_settings(
            scope["measurement_settings"], allow_test=self.allow_test_configs
        )
        if bundle is not None:
            ids = tuple({q.question_version_id for m in bundle.models for q in m.questions})
            frameworks = tuple({a.framework_id for a in bundle.applications})
            knowledge.validate_catalog(
                bundle,
                self.repo.diagnosis_catalog(c, ids),
                self.repo.diagnosis_frameworks(c, frameworks),
            )
        return bundle

    def _prepare(self, c, user, goal_id, mode="INITIAL", baseline_id=None):
        if mode not in ("INITIAL", "REASSESS") or (mode == "REASSESS") != (baseline_id is not None):
            raise AssessmentError("invalid_assessment_mode_or_baseline")
        goal, skills = self.repo.goal(c, goal_id)
        if (
            goal["framework_status"] != "PUBLISHED"
            or not goal["technology_active"]
            or not goal["role_active"]
        ):
            raise AssessmentError("framework_not_published")
        if not goal["is_current"]:
            raise AssessmentError("goal_not_current")
        if not skills or any(not x["is_active"] for x in skills):
            raise AssessmentError("framework_skills_unavailable")
        cfg = self.repo.config(c)
        if cfg is None:
            raise AssessmentError("measurement_configuration_missing")
        try:
            policy, engine = validate_settings(cfg, allow_test=self.allow_test_configs)
        except (ValueError, TypeError, KeyError, OverflowError):
            raise AssessmentError("measurement_configuration_invalid") from None
        try:
            binding = scale_binding(
                cfg["settings"], goal["framework_id"], goal["framework_version"], cfg["scale_key"]
            )
        except LookupError:
            raise AssessmentError("measurement_scale_link_missing") from None
        except (ValueError, TypeError, KeyError):
            raise AssessmentError("measurement_scale_link_invalid") from None
        if len(skills) * policy.stop.min_per_skill > policy.stop.max_total:
            raise AssessmentError("measurement_coverage_invalid")
        scope = {
            "goal_id": str(goal_id),
            "framework_id": str(goal["framework_id"]),
            "framework_version": goal["framework_version"],
            "level": goal["level"],
            "technology": goal["technology"],
            "config_id": str(cfg["id"]),
            "config_version": cfg["version"],
            "target_scale_link": binding,
            "scale_key": cfg["scale_key"],
            "measurement_mode": cfg["measurement_mode"],
            "engine_version": ENGINE_VERSION,
            "engine_config": json_values(engine.__dict__),
            "config_fingerprint": engine.fingerprint,
            "measurement_settings": cfg["settings"],
            "policy": policy.model_dump(
                exclude={"adaptive_selection"} if policy.adaptive_selection is None else set()
            ),
            "skills": {
                str(x["skill_id"]): {
                    "target_theta": float(x["target_theta"]),
                    "weight": float(x["weight"]),
                    "is_required": x["is_required"],
                }
                for x in skills
            },
        }
        try:
            targets = self._coverage_targets(policy, scope)
        except (ValueError, TypeError, KeyError):
            raise AssessmentError("measurement_coverage_invalid") from None
        try:
            bundle = self._diagnosis_bundle(c, scope)
            if bundle is not None:
                scope["knowledge_diagnosis"] = bundle.pin(scope)
        except (ValueError, TypeError, KeyError, OverflowError):
            raise AssessmentError("diagnosis_configuration_invalid") from None
        if mode == "REASSESS":
            self._baseline(c, scope, baseline_id, preparing=True)
        exposed = self.repo.exposed(c, user)
        now = self.repo.now(c)
        pool = [q for q in self.repo.questions(c) if self._eligible(q, scope, policy, now, exposed)]
        # No arbitrary choice of a new parameter version: choose latest eligible per exact question.
        unique = {}
        for q in pool:
            unique.setdefault(str(q["question_version_id"]), q)
        pool = list(unique.values())
        family_skills = {}
        for q in pool:
            family = str(q["family_key"])
            skill = str(q["skill_id"])
            if family in family_skills and family_skills[family] != skill:
                raise AssessmentError("family_skill_conflict")
            family_skills[family] = skill
        families = {str(q["family_key"]) for q in pool}
        if len(families) < policy.stop.max_total:
            raise AssessmentError("candidate_pool_insufficient")
        for skill in scope["skills"]:
            if (
                len({str(q["family_key"]) for q in pool if str(q["skill_id"]) == skill})
                < targets[skill]
            ):
                raise AssessmentError("candidate_coverage_insufficient")
        scope["parameters"] = {
            str(q["question_version_id"]): {
                "parameter_id": str(q["parameter_id"]),
                "parameter_version": q["parameter_version"],
                "b": float(q["b"]),
                "kind": q["parameter_kind"],
                "scale_key": q["scale_key"],
                "skill_id": str(q["skill_id"]),
                "family_key": str(q["family_key"]),
                "content_hash": q["content_hash"],
            }
            for q in pool
        }
        if mode == "REASSESS":
            baseline = self._baseline(c, scope, baseline_id)
            scope["reassessment"] = {
                "baseline_id": str(baseline_id),
                "baseline_measurement_hash": baseline["scope_snapshot"]["measurement_hash"],
                "independence_policy": "UNSEEN_EVER",
                "prior_reset": True,
            }
        scope = json_values(scope)
        scope["measurement_hash"] = digest(scope)
        return scope, policy, engine, pool, now

    def _baseline(self, c, scope, baseline_id, *, preparing=False):
        baseline = self.repo.session(c, baseline_id)
        if str(baseline["goal_id"]) != scope["goal_id"]:
            raise AssessmentError("baseline_goal_mismatch")
        if baseline["status"] != "COMPLETED" or not snapshot_valid(baseline["scope_snapshot"]):
            raise AssessmentError("baseline_unavailable")
        compatible(baseline["scope_snapshot"], scope, require_parameters=not preparing)
        if not c.execute(
            "select app_private.ai_assessment_usable(%s) as ok", (baseline_id,)
        ).fetchone()["ok"]:
            raise AssessmentError("baseline_evidence_unavailable")
        return baseline

    def comparison(self, user, identifier):
        with self.repo.transaction(user, read_only=True) as c:
            self.repo.authorize(c)
            return compare(c, identifier)

    def history(self, user, goal_id, limit=20, cursor=None):
        with self.repo.transaction(user, read_only=True) as c:
            self.repo.authorize(c)
            self.repo.goal(c, goal_id)
            rows = c.execute(
                "select id,mode,baseline_id,status,created_at,finished_at,stop_reason from "
                "app_private.assessments "
                "where goal_id=%s and (%s::uuid is null or id<%s) order by id desc limit %s",
                (goal_id, cursor, cursor, limit),
            ).fetchall()
            if self.exploratory:
                rows += self.exploratory.history(c, goal_id, limit, cursor)
                rows = sorted(rows, key=lambda r: r["id"], reverse=True)[:limit]
            return [{k: str(v) if v is not None else None for k, v in r.items()} for r in rows]

    def readiness(self, user, goal_id, mode="INITIAL", baseline_id=None):
        if self.exploratory and self.exploratory.handles(user, goal=goal_id):
            return self.exploratory.readiness(user, goal_id, mode, baseline_id)
        with self.repo.transaction(user) as c:
            self.repo.authorize(c)
            try:
                if self.repo.open_for_goal(c, goal_id):
                    raise AssessmentError("assessment_already_open")
                self._prepare(c, user, goal_id, mode, baseline_id)
                return Readiness(ready=True, code="ready")
            except AssessmentError as error:
                if error.status in (403, 404):
                    raise
                return Readiness(ready=False, code=error.code)

    def _restore(self, c, row):
        scope = row["scope_snapshot"]
        try:
            expected = digest({k: v for k, v in scope.items() if k != "measurement_hash"})
            if expected != scope["measurement_hash"]:
                raise ValueError("Snapshot hash mismatch")
            if row["mode"] == "REASSESS":
                baseline = self._baseline(c, scope, row["baseline_id"])
                pin = scope["reassessment"]
                if pin != {
                    "baseline_id": str(row["baseline_id"]),
                    "baseline_measurement_hash": baseline["scope_snapshot"]["measurement_hash"],
                    "independence_policy": "UNSEEN_EVER",
                    "prior_reset": True,
                }:
                    raise ValueError("Reassessment baseline pin mismatch")
            cfg = self.repo.config_by_id(c, row["config_id"])
            if (
                cfg is None
                or str(cfg["id"]) != scope["config_id"]
                or cfg["version"] != scope["config_version"]
                or cfg["settings"] != scope["measurement_settings"]
                or cfg["scale_key"] != scope["scale_key"]
                or cfg["measurement_mode"] != scope["measurement_mode"]
            ):
                raise ValueError("Pinned configuration mismatch")
            policy = MeasurementPolicy.model_validate(scope["policy"])
            self._coverage_targets(policy, scope)
            if policy.adaptive_selection and scope["measurement_settings"].get("exclusions"):
                raise ValueError("Unversioned adaptive exclusions")
            if policy != MeasurementPolicy.model_validate(
                scope["measurement_settings"]["assessment_service"]
            ):
                raise ValueError("Measurement policy mismatch")
            if policy.purpose == "TEST" and not self.allow_test_configs:
                raise ValueError("Test session")
            binding = scale_binding(
                scope["measurement_settings"],
                scope["framework_id"],
                scope["framework_version"],
                scope["scale_key"],
            )
            if binding != scope["target_scale_link"]:
                raise ValueError("Target scale link mismatch")
            config = policy.engine_config(scope["scale_key"])
            if (
                config.fingerprint != scope["config_fingerprint"]
                or scope["engine_version"] != ENGINE_VERSION
            ):
                raise ValueError("Config mismatch")
            if scope["engine_config"] != json_values(config.__dict__):
                raise ValueError("Config mismatch")
            try:
                configured = self._diagnosis_bundle(c, scope)
                if configured is not None:
                    framework = self.repo.diagnosis_goal_framework(c, row["goal_id"])
                    if framework is None or (str(framework["id"]), framework["version"]) != (
                        scope["framework_id"],
                        scope["framework_version"],
                    ):
                        raise ValueError("Diagnosis framework differs from immutable learner goal")
                bundle = knowledge.pinned_bundle(scope, allow_test=self.allow_test_configs)
            except (ValueError, TypeError, KeyError):
                raise AssessmentError("diagnosis_state_invalid") from None
            states = {}
            infos = {}
            for saved in self.repo.states(c, row["id"]):
                key = str(saved["skill_id"])
                info = saved["diagnosis_state"]
                state = PosteriorState.from_dict(info["posterior"], expected_config=config)
                if (
                    list(state.log_weights) != saved["log_weights"]
                    or state.answered_count != saved["answered_count"]
                ):
                    raise ValueError("Posterior storage mismatch")
                boundary = info["boundary"]
                if (
                    boundary["config_fingerprint"] != config.fingerprint
                    or boundary["answered_count"] != state.answered_count
                    or boundary["policy_version"] != policy.boundary.version
                    or type(boundary["warning"]) is not bool
                ):
                    raise ValueError("Boundary diagnostics mismatch")
                try:
                    knowledge.restore_skill(bundle, info, key, str(row["id"]))
                except (ValueError, TypeError, KeyError, ArithmeticError):
                    raise AssessmentError("diagnosis_state_invalid") from None
                states[key] = state
                infos[key] = info
            if set(states) != set(scope["skills"]):
                raise ValueError("Skill scope mismatch")
            return scope, policy, states, infos
        except (ValueError, TypeError, KeyError, LookupError, OverflowError):
            raise AssessmentError("measurement_state_invalid", 409) from None

    def _command(self, user, key, operation, payload, run, identifier=None):
        request_hash = digest(payload)
        with self.repo.transaction(user) as c:
            self.repo.authorize(c)
            self.repo.lock_evidence(c)
            self.repo.lock_owner(c, user)
            cached = self.repo.receipt(c, user, operation, key, request_hash)
            if cached is not None:
                result = cached
            else:
                row = self.repo.session(c, identifier, lock=True) if identifier else None
                now = self.repo.now(c)
                expired = None
                if (
                    row
                    and row["status"] in ("ACTIVE", "PAUSED")
                    and operation != "assessment.cancel"
                ):
                    if now >= timestamp(row["expires_at"]):
                        expired = "assessment_expired"
                    else:
                        issued = self.repo.issued(c, row["id"], lock=True)
                        if issued and now >= timestamp(issued["selection_trace"]["expires_at"]):
                            expired = "item_expired"
                if expired:
                    self._cancel(c, row, expired.upper(), now)
                    result = self.repo.present(c, row["id"])
                    result["_error"] = expired
                else:
                    result = run(c, row, now)
                self.repo.record(c, user, operation, key, request_hash, UUID(result["id"]), result)
        if result.get("_error"):
            raise AssessmentError(result["_error"])
        return Session.model_validate(result)

    def start(self, user, goal_id, key, mode="INITIAL", baseline_id=None):
        if self.exploratory and self.exploratory.handles(user, goal=goal_id):
            return self.exploratory.start(user, goal_id, key, mode, baseline_id)

        def run(c, _, now):
            if self.exploratory and self.exploratory.row(c):
                raise AssessmentError("assessment_already_open")
            if self.repo.open_for_goal(c, goal_id):
                raise AssessmentError("assessment_already_open")
            scope, policy, engine, pool, now = self._prepare(c, user, goal_id, mode, baseline_id)
            create = self.repo.create if mode == "INITIAL" else self.repo.create_reassessment
            args = () if mode == "INITIAL" else (baseline_id,)
            row = create(
                c,
                goal_id,
                UUID(scope["config_id"]),
                scope,
                now,
                now + timedelta(seconds=policy.session_seconds),
                *args,
            )
            for q in pool:
                self.repo.add_candidate(c, row["id"], q)
            state = initialize(engine)
            bundle = knowledge.pinned_bundle(scope, allow_test=self.allow_test_configs)
            for skill in scope["skills"]:
                info = {
                    "posterior": state.to_dict(),
                    "boundary": diagnostics(state, policy.boundary),
                }
                diagnostic = knowledge.initialize_skill(bundle, skill, str(row["id"]))
                if diagnostic is not None:
                    info["knowledge_diagnosis"] = diagnostic
                self.repo.add_state(c, row["id"], UUID(skill), state, info)
            self._advance(c, user, row, now)
            return self.repo.present(c, row["id"])

        return self._command(
            user,
            key,
            "assessment.start",
            {"goal_id": str(goal_id), "mode": mode}
            | ({"baseline_id": str(baseline_id)} if mode == "REASSESS" else {}),
            run,
        )

    def _pool(self, c, user, row, scope, policy, now):
        exposed = self.repo.exposed(c, user)
        pool = []
        for q in self.repo.candidates(c, row["id"]):
            pin = scope["parameters"].get(str(q["question_version_id"]))
            if pin is None:
                raise AssessmentError("candidate_snapshot_invalid")
            if (
                str(q["parameter_id"]) != pin["parameter_id"]
                or q["parameter_version"] != pin["parameter_version"]
                or float(q["b"]) != pin["b"]
                or q["parameter_kind"] != pin["kind"]
                or q["scale_key"] != pin["scale_key"]
                or str(q["skill_id"]) != pin["skill_id"]
                or str(q["family_key"]) != pin["family_key"]
                or q["content_hash"] != pin["content_hash"]
            ):
                raise AssessmentError("candidate_snapshot_invalid")
            if self._eligible(q, scope, policy, now, exposed):
                pool.append(q)
        return pool

    @staticmethod
    def _coverage_targets(policy, scope):
        if policy.adaptive_selection is None:
            return {k: policy.stop.min_per_skill for k in scope["skills"]}
        return policy.adaptive_selection.targets(
            scope["framework_id"],
            scope["framework_version"],
            scope["skills"],
            policy.stop.min_per_skill,
            policy.stop.max_total,
        )

    @staticmethod
    def _sufficient(policy, states, infos, targets=None):
        return sum(s.answered_count for s in states.values()) >= policy.stop.min_total and all(
            s.answered_count >= (targets[k] if targets is not None else policy.stop.min_per_skill)
            and estimate(s).sd is not None
            and estimate(s).sd <= policy.stop.max_sd
            and not infos[k]["boundary"]["warning"]
            for k, s in states.items()
        )

    def _advance(self, c, user, row, now):
        scope, policy, states, infos = self._restore(c, row)
        issued = self.repo.issued(c, row["id"])
        if issued:
            q = next(
                (
                    q
                    for q in self.repo.candidates(c, row["id"])
                    if str(q["question_version_id"]) == str(issued["question_version_id"])
                ),
                None,
            )
            if q is not None and self._eligible(q, scope, policy, now, set()):
                return
            self.repo.void(c, issued["id"], "WITHDRAWN")
        total = sum(s.answered_count for s in states.values())
        reason = (
            "SUFFICIENT"
            if self._sufficient(policy, states, infos, self._coverage_targets(policy, scope))
            else "MAX_ITEMS"
            if total >= policy.stop.max_total
            else None
        )
        pool = self._pool(c, user, row, scope, policy, now) if reason is None else []
        if reason is None and not pool:
            reason = "NO_ELIGIBLE_ITEMS"
        decision = None
        if reason is None and policy.adaptive_selection:
            try:
                bundle = knowledge.pinned_bundle(scope, allow_test=self.allow_test_configs)
                model_states = []
                for skill in states:
                    restored = knowledge.restore_skill(bundle, infos[skill], skill, str(row["id"]))
                    if restored is not None:
                        model_states.extend(restored.states)
                history = self.repo.selection_history(c, row["id"])
                context = adaptive.Context(
                    context_id=str(row["id"]),
                    issuance_index=max((x["slot_no"] for x in history), default=0) + 1,
                    remaining=policy.stop.max_total - total,
                    posteriors=states,
                    counts={k: s.answered_count for k, s in states.items()},
                    targets=self._coverage_targets(policy, scope),
                    role_weights={k: v["weight"] for k, v in scope["skills"].items()},
                    config_fingerprint=scope["config_fingerprint"],
                    scope_fingerprint=scope["measurement_hash"],
                    models=bundle.models if bundle else (),
                    diagnosis_states=tuple(model_states),
                    model_scope_fingerprint=adaptive.fingerprint(scope["knowledge_diagnosis"])
                    if bundle
                    else None,
                    history=tuple(
                        (
                            scope["parameters"][str(x["question_version_id"])]["skill_id"],
                            x["is_correct"],
                        )
                        for x in history
                        if x["state"] == "ANSWERED"
                    ),
                )
                decision = adaptive.select(pool, context, policy.adaptive_selection)
                reason = decision.stop_reason
            except (ValueError, TypeError, KeyError, OverflowError, ArithmeticError):
                raise AssessmentError("selection_failed") from None
        if reason:
            self.repo.status(c, row["id"], "COMPLETED", reason=reason, now=now)
            # Completion always commits all skill results, but may publish no ability conclusion.
            answered = self.repo.answered_question_ids(c, row["id"])
            live = {str(q["question_version_id"]): q for q in self.repo.candidates(c, row["id"])}
            evidence_valid = all(
                key in live and self._eligible(live[key], scope, policy, now, set())
                for key in answered
            )
            for key, state in states.items():
                result = estimate(state)
                allowed = (
                    policy.purpose == "OPERATIONAL"
                    and scope["measurement_mode"] == "CALIBRATED"
                    and policy.parameter_kind == "CALIBRATED"
                    and evidence_valid
                    and self._sufficient(
                        policy, states, infos, self._coverage_targets(policy, scope)
                    )
                )
                target = scope["skills"][key]["target_theta"]
                status = ("MET" if result.eap >= target else "BELOW") if allowed else "INSUFFICIENT"
                self.repo.result(
                    c,
                    row["id"],
                    UUID(key),
                    result,
                    target,
                    status,
                    policy.parameter_kind,
                    scope["scale_key"],
                    allowed,
                    "VALIDATED_POLICY" if allowed else "INSUFFICIENT_TEST_EXPLORATORY_OR_WITHDRAWN",
                    knowledge_diagnosis=knowledge.internal_result(
                        knowledge.pinned_bundle(scope, allow_test=self.allow_test_configs),
                        infos[key],
                        key,
                        str(row["id"]),
                        ability_eligible=allowed,
                    ),
                )
            return
        chosen = (
            decision.candidate
            if decision
            else self.selector.select(pool, {k: s.answered_count for k, s in states.items()})
        )
        deadline = min(now + timedelta(seconds=policy.item_seconds), timestamp(row["expires_at"]))
        self.repo.issue(
            c,
            row["id"],
            chosen,
            now,
            (
                decision.trace
                if decision
                else {
                    "method": policy.selection,
                    "config_fingerprint": scope["config_fingerprint"],
                    "selection_reason": "fewest_primary_skill_answers_then_uuid",
                }
            )
            | {"expires_at": deadline.isoformat()},
        )

    def answer(self, user, identifier, item_id, option, key):
        if self.exploratory and self.exploratory.handles(user, identifier):
            return self.exploratory.command(
                user,
                key,
                "answer",
                {"session": str(identifier), "item_id": str(item_id), "option_id": option},
                identifier,
            )

        def run(c, row, now):
            if row["status"] != "ACTIVE":
                raise AssessmentError("assessment_not_active")
            scope, policy, states, infos = self._restore(c, row)
            item = self.repo.issued(c, identifier, lock=True)
            if not item or str(item["id"]) != str(item_id):
                raise AssessmentError("item_not_current")
            if now >= timestamp(item["selection_trace"]["expires_at"]):
                self._cancel(c, row, "ITEM_EXPIRED", now)
                result = self.repo.present(c, identifier)
                result["_error"] = "item_expired"
                return result
            q = next(
                (
                    q
                    for q in self.repo.candidates(c, identifier)
                    if str(q["question_version_id"]) == str(item["question_version_id"])
                ),
                None,
            )
            # Current item already has its own exposure; validate all other hard predicates.
            if q is None or not self._eligible(q, scope, policy, now, set()):
                self.repo.void(c, item["id"], "WITHDRAWN")
                self._advance(c, user, row, now)
                result = self.repo.present(c, identifier)
                result["_error"] = "item_withdrawn"
                return result
            pin = scope["parameters"][str(q["question_version_id"])]
            if str(q["parameter_id"]) != pin["parameter_id"] or float(q["b"]) != pin["b"]:
                raise AssessmentError("candidate_snapshot_invalid")
            if option not in {v["id"] for v in q["options"]}:
                raise AssessmentError("invalid_option", 422)
            skill = str(q["skill_id"])
            try:
                state = update(states[skill], pin["b"], option == q["correct_option"])
                boundary = diagnostics(state, policy.boundary, infos[skill]["boundary"])
            except (ValueError, TypeError, OverflowError, ArithmeticError):
                raise AssessmentError("measurement_update_failed") from None
            try:
                diagnostic = knowledge.answer_skill(
                    knowledge.pinned_bundle(scope, allow_test=self.allow_test_configs),
                    infos[skill],
                    skill,
                    str(identifier),
                    Evidence(
                        item_id=str(item["id"]),
                        question_version_id=str(q["question_version_id"]),
                        family_id=str(q["family_key"]),
                        option_id=option,
                    ),
                )
            except (ValueError, TypeError, KeyError, ArithmeticError):
                raise AssessmentError("diagnosis_update_failed") from None
            updated_info = {**infos[skill], "posterior": state.to_dict(), "boundary": boundary}
            if diagnostic is not None:
                updated_info["knowledge_diagnosis"] = diagnostic
            self.repo.answer(c, item["id"], option, option == q["correct_option"], now)
            self.repo.update_state(
                c,
                identifier,
                UUID(skill),
                state,
                updated_info,
            )
            self._advance(c, user, row, now)
            result = self.repo.present(c, identifier)
            result["accepted_item_id"] = str(item_id)
            return result

        return self._command(
            user,
            key,
            "assessment.answer",
            {"session": str(identifier), "item": str(item_id), "option": option},
            run,
            identifier,
        )

    def next_item(self, user, identifier, key):
        if self.exploratory and self.exploratory.handles(user, identifier):
            return self.exploratory.command(
                user, key, "next", {"session": str(identifier)}, identifier
            )

        def run(c, row, now):
            if row["status"] != "ACTIVE":
                raise AssessmentError("assessment_not_active")
            self._advance(c, user, row, now)
            return self.repo.present(c, identifier)

        return self._command(
            user, key, "assessment.next", {"session": str(identifier)}, run, identifier
        )

    def _cancel(self, c, row, reason, now):
        if row["status"] == "PAUSED":
            self.repo.status(c, row["id"], "ACTIVE")
        item = self.repo.issued(c, row["id"], lock=True)
        if item:
            self.repo.void(c, item["id"], reason)
        self.repo.status(c, row["id"], "CANCELLED", reason=reason, now=now)

    def transition(self, user, identifier, action, key):
        if self.exploratory and self.exploratory.handles(user, identifier):
            return self.exploratory.command(
                user, key, action, {"session": str(identifier)}, identifier
            )

        def run(c, row, now):
            if row["status"] in ("COMPLETED", "CANCELLED"):
                raise AssessmentError("assessment_terminal")
            if action == "cancel":
                self._cancel(c, row, "USER_CANCELLED", now)
            elif action == "pause":
                if row["status"] != "ACTIVE":
                    raise AssessmentError("assessment_not_active")
                self._restore(c, row)
                self.repo.status(c, identifier, "PAUSED")
            elif action == "resume":
                if row["status"] != "PAUSED":
                    raise AssessmentError("assessment_not_paused")
                self._restore(c, row)
                self.repo.status(c, identifier, "ACTIVE")
            else:
                raise AssessmentError("invalid_transition", 422)
            return self.repo.present(c, identifier)

        return self._command(
            user, key, "assessment." + action, {"session": str(identifier)}, run, identifier
        )

    def get(self, user, identifier=None):
        if self.exploratory and self.exploratory.handles(user, identifier):
            return self.exploratory.get(user, identifier)
        with self.repo.transaction(user, read_only=True) as c:
            self.repo.authorize(c)
            if identifier is None:
                current = self.repo.current(c)
                if current is None:
                    return None
                identifier = current["id"]
            row = self.repo.session(c, identifier)
            self._restore(c, row)
            return Session.model_validate(self.repo.present(c, identifier))

    def finish(self, user, identifier, key):
        if self.exploratory and self.exploratory.handles(user, identifier):
            return self.exploratory.command(
                user, key, "finish", {"session": str(identifier)}, identifier
            )

        def run(c, row, now):
            if row["status"] != "ACTIVE":
                raise AssessmentError("assessment_not_active")
            if self.repo.issued(c, identifier):
                raise AssessmentError("stop_condition_not_met")
            self._advance(c, user, row, now)
            result = self.repo.present(c, identifier)
            if result["status"] != "COMPLETED":
                raise AssessmentError("stop_condition_not_met")
            return result

        return self._command(
            user, key, "assessment.finish", {"session": str(identifier)}, run, identifier
        )
