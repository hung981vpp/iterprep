"""Strict server-owned measurement policies. No client can supply these settings."""

from typing import Literal
from uuid import UUID

import numpy as np
from pydantic import BaseModel, ConfigDict, Field, StrictBool, model_validator

from app.assessment.adaptive import AdaptivePolicy, Strategy
from app.assessment.psychometrics import ENGINE_VERSION, EAPConfig, build_grid, initialize


class Policy(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, allow_inf_nan=False)


class ExplicitEAPConfig(Policy):
    # No service-level defaults: the pure Phase 4 engine remains unchanged.
    grid_min: float
    grid_max: float
    grid_step: float
    prior_mean: float
    prior_sd: float
    quadrature: Literal["trapezoid", "rectangle"]
    scale_key: str = Field(min_length=1)


class ScaleLink(Policy):
    framework_id: str
    framework_version: int = Field(gt=0)
    link_version: int = Field(gt=0)
    scale_key: str = Field(min_length=1)
    evidence_ref: str = Field(min_length=1)

    @model_validator(mode="after")
    def identity(self):
        if str(UUID(self.framework_id)) != self.framework_id:
            raise ValueError("Canonical framework UUID required")
        if not self.evidence_ref.strip() or not self.scale_key.strip():
            raise ValueError("Explicit scale/evidence required")
        return self


def scale_binding(settings, framework_id, framework_version, scale_key):
    raw = settings.get("framework_scale_links")
    if not isinstance(raw, list) or not raw:
        raise ValueError("Missing framework-scale links")
    links = [ScaleLink.model_validate(item) for item in raw]
    if len({link.framework_id for link in links}) != len(links):
        raise ValueError("Duplicate framework-scale link")
    link = next((link for link in links if link.framework_id == str(framework_id)), None)
    if link is None:
        raise LookupError("No link for this framework")
    if link.framework_version != framework_version or link.scale_key != scale_key:
        raise ValueError("Incompatible target scale")
    return link.model_dump()


class BoundaryPolicy(Policy):
    version: str = Field(min_length=1)
    accepted: StrictBool
    evidence_ref: str = Field(min_length=1)
    edge_band: float = Field(gt=0)
    mass_threshold: float = Field(gt=0, lt=1)
    distance_threshold: float = Field(ge=0)
    credible_level: float = Field(gt=0, lt=1)
    sticky: StrictBool


class StopPolicy(Policy):
    min_total: int = Field(gt=0, le=10000)
    max_total: int = Field(gt=0, le=10000)
    min_per_skill: int = Field(gt=0)
    max_sd: float = Field(gt=0)

    @model_validator(mode="after")
    def counts(self):
        if self.min_total > self.max_total:
            raise ValueError("Minimum exceeds maximum")
        return self


class MeasurementPolicy(Policy):
    schema_version: Literal[1]
    purpose: Literal["OPERATIONAL", "TEST"]
    evidence_ref: str = Field(min_length=1)
    engine_version: str
    eap: ExplicitEAPConfig
    boundary: BoundaryPolicy
    stop: StopPolicy
    selection: Literal["ROUND_ROBIN_UUID_V1"] | Strategy
    adaptive_selection: AdaptivePolicy | None = None
    family_policy: Literal["UNSEEN_EVER"]
    parameter_kind: Literal["CALIBRATED", "PROVISIONAL"]
    session_seconds: int = Field(gt=0, le=86400)
    item_seconds: int = Field(gt=0, le=86400)

    @model_validator(mode="after")
    def selection_policy(self):
        adaptive = self.adaptive_selection
        if self.selection == "ROUND_ROBIN_UUID_V1":
            if adaptive is not None:
                raise ValueError("Legacy selector cannot carry an adaptive policy")
        elif (
            adaptive is None
            or adaptive.strategy != self.selection
            or adaptive.purpose != self.purpose
        ):
            raise ValueError("Explicit matching versioned selection policy required")
        return self

    def engine_config(self, scale_key: str) -> EAPConfig:
        if self.engine_version != ENGINE_VERSION:
            raise ValueError("Unsupported measurement engine")
        config = EAPConfig(**self.eap.model_dump())
        if config.scale_key != scale_key:
            raise ValueError("Measurement scale mismatch")
        if self.boundary.edge_band >= (config.grid_max - config.grid_min) / 2:
            raise ValueError("Boundary bands overlap")
        if not self.boundary.accepted:
            raise ValueError("Boundary policy not accepted")
        return config


def validate_settings(row, *, allow_test=False):
    policy = MeasurementPolicy.model_validate(row["settings"]["assessment_service"])
    if policy.purpose == "TEST" and not allow_test:
        raise ValueError("Test configuration is not available to the runtime service")
    if policy.adaptive_selection and row["settings"].get("exclusions"):
        raise ValueError("New selectors require exclusions in the versioned adaptive policy only")
    config = policy.engine_config(row["scale_key"])
    if row["algorithm_version"] != ENGINE_VERSION:
        raise ValueError("Config engine mismatch")
    if row["measurement_mode"] == "CALIBRATED" and policy.parameter_kind != "CALIBRATED":
        raise ValueError("Wrong parameter kind")
    if not np.allclose(row["settings"]["grid"], build_grid(config), atol=1e-12, rtol=0):
        raise ValueError("Legacy grid differs from engine grid")
    weights = np.asarray(row["settings"]["prior"], dtype=float)
    if weights.shape != (config.point_count,) or not np.all(np.isfinite(weights)):
        raise ValueError("Invalid configured prior")
    if not np.allclose(weights, np.exp(initialize(config).log_weights), atol=1e-12, rtol=0):
        raise ValueError("Configured prior differs from engine prior")
    if (
        row["settings"]["min_items"] != policy.stop.min_total
        or row["settings"]["max_items"] != policy.stop.max_total
    ):
        raise ValueError("Stop policies differ")
    return policy, config
