"""Pure Rasch 1PL / grid EAP. Numeric computation is not official assessment eligibility."""

from __future__ import annotations

import hashlib
import json
import math
from collections.abc import Iterable
from dataclasses import asdict, dataclass
from numbers import Integral, Real
from typing import Any

import numpy as np
from numpy.typing import ArrayLike, NDArray
from scipy.special import expit, logsumexp

ENGINE_VERSION = "1.0.0-dev"
STATE_SCHEMA_VERSION = 1
NORMALIZATION_TOLERANCE = 1e-10
MAX_GRID_POINTS = 1_000_001  # Resource guard, not a psychometric threshold.
FloatArray = NDArray[np.float64]


def _scalar(value: Any, name: str) -> float:
    if isinstance(value, (bool, np.bool_)) or not isinstance(value, Real):
        raise TypeError(f"{name} must be a real number, not a bool/string")
    result = float(value)
    if not math.isfinite(result):
        raise ValueError(f"{name} must be finite")
    return result


def _array(value: ArrayLike, name: str) -> FloatArray:
    if isinstance(value, (list, tuple)):
        if any(
            isinstance(x, (bool, np.bool_)) or not isinstance(x, Real)
            for x in np.asarray(value, dtype=object).flat
        ):
            raise TypeError(f"{name} must contain only real numbers")
    raw = np.asarray(value)
    if raw.dtype.kind not in "iuf":
        raise TypeError(f"{name} must contain real numbers, not bool/string/complex")
    with np.errstate(over="raise", invalid="raise"):
        result = np.asarray(raw, dtype=np.float64)
    if not np.all(np.isfinite(result)):
        raise ValueError(f"{name} must be finite")
    return result


def _difference(theta: ArrayLike, b: ArrayLike) -> FloatArray:
    with np.errstate(over="raise", invalid="raise"):
        try:
            return np.subtract(_array(theta, "theta"), _array(b, "b"))
        except FloatingPointError as error:
            raise ValueError("theta-b is outside representable float64 arithmetic") from error


def rasch_probability(theta: ArrayLike, b: ArrayLike) -> float | FloatArray:
    """Stable sigmoid(theta-b), with NumPy broadcasting and no parameter/probability clipping."""
    result = expit(_difference(theta, b))
    return float(result) if result.ndim == 0 else result


def item_information(theta: ArrayLike, b: ArrayLike) -> float | FloatArray:
    """P*(1-P), using the stable complementary sigmoid before P rounds to exactly one."""
    d = _difference(theta, b)
    result = expit(d) * expit(-d)
    return float(result) if result.ndim == 0 else result


@dataclass(frozen=True)
class EAPConfig:
    grid_min: float = -5.0
    grid_max: float = 5.0
    grid_step: float = 0.05
    prior_mean: float = 0.0
    prior_sd: float = 1.0
    quadrature: str = "trapezoid"
    scale_key: str = "rasch-logit-development-v1"

    def __post_init__(self) -> None:
        for name in ("grid_min", "grid_max", "grid_step", "prior_mean", "prior_sd"):
            object.__setattr__(self, name, _scalar(getattr(self, name), name))
        if self.grid_min >= self.grid_max or self.grid_step <= 0 or self.prior_sd <= 0:
            raise ValueError("Grid bounds, positive step and positive prior SD are required")
        intervals = (self.grid_max - self.grid_min) / self.grid_step
        if not math.isfinite(intervals) or not 1 <= intervals <= MAX_GRID_POINTS - 1:
            raise ValueError("Grid size is outside resource/numeric limits")
        if not math.isclose(intervals, round(intervals), abs_tol=1e-8, rel_tol=0):
            raise ValueError("Grid span must be an integer multiple of its step")
        if self.quadrature not in ("trapezoid", "rectangle"):
            raise ValueError("Unknown quadrature convention")
        if not isinstance(self.scale_key, str) or not self.scale_key.strip():
            raise ValueError("A nonempty scale key is required")
        _prior_logs(self)  # Reject unrepresentable prior/grid combinations now, not on update.

    @property
    def point_count(self) -> int:
        return round((self.grid_max - self.grid_min) / self.grid_step) + 1

    @property
    def fingerprint(self) -> str:
        payload = json.dumps(asdict(self), sort_keys=True, separators=(",", ":"), allow_nan=False)
        return hashlib.sha256(payload.encode()).hexdigest()


def build_grid(config: EAPConfig) -> FloatArray:
    if not isinstance(config, EAPConfig):
        raise TypeError("EAPConfig required")
    with np.errstate(over="raise", invalid="raise"):
        try:
            grid = np.linspace(
                config.grid_min, config.grid_max, config.point_count, dtype=np.float64
            )
        except FloatingPointError as error:
            raise ValueError("Grid outside representable float64 arithmetic") from error
    if not np.all(np.isfinite(grid)):
        raise ValueError("Grid must be finite")
    if not np.all(np.diff(grid) > 0):
        raise ValueError("Grid step cannot be resolved at these float64 coordinates")
    return grid


def _normalize(logs: FloatArray) -> FloatArray:
    if not np.all(np.isfinite(logs)):
        raise ValueError("Log weights must be finite")
    with np.errstate(over="raise", invalid="raise", divide="raise", under="ignore"):
        try:
            shifted = logs - np.max(logs)
            result = shifted - logsumexp(shifted)
        except FloatingPointError as error:
            raise ValueError("Posterior outside representable arithmetic") from error
    if not np.all(np.isfinite(result)):
        raise ValueError("Posterior normalization failed")
    return result


def _prior_logs(config: EAPConfig) -> FloatArray:
    grid = build_grid(config)
    center = grid[len(grid) // 2]
    # Difference of squares, relative to an anchor; avoids subtracting huge common log density.
    with np.errstate(over="raise", invalid="raise", divide="raise", under="ignore"):
        try:
            logs = (
                -0.5
                * ((grid - center) / config.prior_sd)
                * (
                    (grid - config.prior_mean) / config.prior_sd
                    + (center - config.prior_mean) / config.prior_sd
                )
            )
            if config.quadrature == "trapezoid":
                logs[[0, -1]] += math.log(0.5)
            return _normalize(logs)
        except FloatingPointError as error:
            raise ValueError("Grid/prior outside representable float64 arithmetic") from error


@dataclass(frozen=True)
class Estimate:
    answered_count: int
    status: str
    eap: float | None
    variance: float | None
    sd: float | None


@dataclass(frozen=True)
class PosteriorState:
    config: EAPConfig
    log_weights: tuple[float, ...]
    answered_count: int = 0

    def __post_init__(self) -> None:
        if not isinstance(self.config, EAPConfig):
            raise TypeError("State requires EAPConfig")
        if isinstance(self.answered_count, (bool, np.bool_)) or not isinstance(
            self.answered_count, Integral
        ):
            raise TypeError("answered_count must be an integer")
        if self.answered_count < 0:
            raise ValueError("answered_count must be nonnegative")
        logs = _array(self.log_weights, "log_weights")
        if logs.ndim != 1 or len(logs) != self.config.point_count:
            raise ValueError("Posterior length does not match grid")
        if abs(float(logsumexp(logs))) > NORMALIZATION_TOLERANCE:
            raise ValueError("Log posterior must already be normalized")
        if self.answered_count == 0 and not np.allclose(
            logs, _prior_logs(self.config), atol=NORMALIZATION_TOLERANCE, rtol=0
        ):
            raise ValueError("An unobserved state must equal its configured prior")
        object.__setattr__(self, "log_weights", tuple(float(x) for x in logs))
        object.__setattr__(self, "answered_count", int(self.answered_count))

    def to_dict(self) -> dict[str, Any]:
        return {
            "state_schema_version": STATE_SCHEMA_VERSION,
            "engine_version": ENGINE_VERSION,
            "config": asdict(self.config),
            "config_fingerprint": self.config.fingerprint,
            "answered_count": self.answered_count,
            "log_weights": list(self.log_weights),
        }

    def to_json(self) -> str:
        return json.dumps(self.to_dict(), sort_keys=True, separators=(",", ":"), allow_nan=False)

    @classmethod
    def from_dict(
        cls, value: dict[str, Any], *, expected_config: EAPConfig | None = None
    ) -> PosteriorState:
        fields = {
            "state_schema_version",
            "engine_version",
            "config",
            "config_fingerprint",
            "answered_count",
            "log_weights",
        }
        if not isinstance(value, dict) or set(value) != fields:
            raise ValueError("Invalid posterior structure")
        if type(value["state_schema_version"]) is not int or value["state_schema_version"] != 1:
            raise ValueError("Unsupported state schema")
        if value["engine_version"] != ENGINE_VERSION or not isinstance(value["config"], dict):
            raise ValueError("Incompatible engine/config")
        if not isinstance(value["log_weights"], list):
            raise ValueError("Serialized log_weights must be a list")
        if set(value["config"]) != set(EAPConfig.__dataclass_fields__):
            raise ValueError("Serialized config must contain every measurement setting")
        config = EAPConfig(**value["config"])
        if config.fingerprint != value["config_fingerprint"]:
            raise ValueError("Config fingerprint mismatch")
        if expected_config is not None and config != expected_config:
            raise ValueError("Incompatible grid/prior/scale; migrate explicitly")
        return cls(config, tuple(value["log_weights"]), value["answered_count"])

    @classmethod
    def from_json(cls, payload: str, *, expected_config: EAPConfig | None = None) -> PosteriorState:
        if not isinstance(payload, str):
            raise TypeError("Serialized posterior must be JSON text")
        return cls.from_dict(json.loads(payload), expected_config=expected_config)


def initialize(config: EAPConfig | None = None) -> PosteriorState:
    config = config if config is not None else EAPConfig()
    return PosteriorState(config, tuple(_prior_logs(config)))


def update(state: PosteriorState, b: Real, response: bool | int) -> PosteriorState:
    """One primary-skill numeric update. Idempotency/eligibility belong to Assessment Service."""
    if not isinstance(state, PosteriorState):
        raise TypeError("PosteriorState required")
    b = _scalar(b, "b")
    if not isinstance(response, (bool, np.bool_, Integral)) or response not in (0, 1):
        raise ValueError("Response must be a bool or integer 0/1")
    grid = build_grid(state.config)
    d = _difference(grid, b)
    anchor = grid[len(grid) // 2]
    # Analytically remove a theta-independent likelihood constant before adding prior logs.
    # A rare correct response at b=1e300 still tilts by exp(theta), rather than losing theta.
    with np.errstate(over="raise", invalid="raise", divide="raise", under="ignore"):
        try:
            if response:
                likelihood = (
                    grid - anchor - np.logaddexp(0, d) if b >= anchor else -np.logaddexp(0, -d)
                )
            else:
                likelihood = (
                    -(grid - anchor) - np.logaddexp(0, -d) if b <= anchor else -np.logaddexp(0, d)
                )
            logs = _normalize(np.asarray(state.log_weights) + likelihood)
        except FloatingPointError as error:
            raise ValueError("Update outside representable float64 arithmetic") from error
    return PosteriorState(state.config, tuple(logs), state.answered_count + 1)


def distribution_moments(state: PosteriorState) -> tuple[float, float, float]:
    """Numeric moments including the prior, for selection only before any response."""
    if not isinstance(state, PosteriorState):
        raise TypeError("PosteriorState required")
    grid = build_grid(state.config)
    with np.errstate(over="raise", invalid="raise", under="ignore"):
        try:
            weights = np.exp(state.log_weights)
            mean = float(np.average(grid, weights=weights))
            variance = float(np.average((grid - mean) ** 2, weights=weights))
        except FloatingPointError as error:
            raise ValueError("Moments outside representable arithmetic") from error
    if not math.isfinite(mean) or not math.isfinite(variance) or variance < 0:
        raise ValueError("Invalid posterior moments")
    return mean, variance, math.sqrt(variance)


def estimate(state: PosteriorState) -> Estimate:
    if not isinstance(state, PosteriorState):
        raise TypeError("PosteriorState required")
    if state.answered_count == 0:
        return Estimate(0, "UNMEASURED", None, None, None)
    mean, variance, sd = distribution_moments(state)
    return Estimate(state.answered_count, "OBSERVED", mean, variance, sd)


def expected_information(state: PosteriorState, b: ArrayLike) -> float | FloatArray:
    """Integrate item information over the state; b may be scalar or a vector/array."""
    if not isinstance(state, PosteriorState):
        raise TypeError("PosteriorState required")
    difficulties = _array(b, "b")
    information = item_information(build_grid(state.config), difficulties[..., None])
    with np.errstate(under="ignore"):
        value = np.average(information, axis=-1, weights=np.exp(state.log_weights))
    return float(value) if value.ndim == 0 else value


@dataclass(frozen=True)
class MultiSkillState:
    skills: tuple[tuple[str, PosteriorState], ...]

    def __post_init__(self) -> None:
        pairs = tuple((key, state) for key, state in self.skills)
        if not pairs or any(not isinstance(k, str) or not k.strip() for k, _ in pairs):
            raise ValueError("Nonempty skill identifiers required")
        if len({key for key, _ in pairs}) != len(pairs):
            raise ValueError("Duplicate skill identifier")
        if any(not isinstance(state, PosteriorState) for _, state in pairs):
            raise TypeError("Each skill needs an immutable PosteriorState")
        object.__setattr__(self, "skills", tuple(sorted(pairs, key=lambda pair: pair[0])))

    @classmethod
    def initialize(
        cls, skill_ids: Iterable[str], config: EAPConfig | None = None
    ) -> MultiSkillState:
        if isinstance(skill_ids, str):
            raise TypeError("Pass a collection of skill IDs")
        return cls(tuple((key, initialize(config)) for key in skill_ids))

    def for_skill(self, skill_id: str) -> PosteriorState:
        for key, state in self.skills:
            if key == skill_id:
                return state
        raise KeyError(skill_id)

    def update_skill(self, skill_id: str, b: Real, response: bool | int) -> MultiSkillState:
        self.for_skill(skill_id)  # Reject unknown skill before constructing any state.
        return MultiSkillState(
            tuple(
                (key, update(state, b, response) if key == skill_id else state)
                for key, state in self.skills
            )
        )

    def to_dict(self) -> dict[str, Any]:
        return {key: state.to_dict() for key, state in self.skills}

    def to_json(self) -> str:
        return json.dumps(self.to_dict(), sort_keys=True, separators=(",", ":"), allow_nan=False)

    @classmethod
    def from_json(
        cls, payload: str, *, expected_config: EAPConfig | None = None
    ) -> MultiSkillState:
        if not isinstance(payload, str):
            raise TypeError("Serialized skills must be JSON text")
        return cls.from_dict(json.loads(payload), expected_config=expected_config)

    @classmethod
    def from_dict(
        cls, value: dict[str, Any], *, expected_config: EAPConfig | None = None
    ) -> MultiSkillState:
        if not isinstance(value, dict):
            raise TypeError("Multi-skill state must be an object")
        return cls(
            tuple(
                (key, PosteriorState.from_dict(state, expected_config=expected_config))
                for key, state in value.items()
            )
        )
