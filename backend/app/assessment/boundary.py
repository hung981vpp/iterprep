"""Numerical diagnostics inside the fixed truncated posterior, never outside-domain mass."""

import math

import numpy as np
from scipy.special import logsumexp

from app.assessment.configuration import BoundaryPolicy
from app.assessment.psychometrics import PosteriorState, build_grid, distribution_moments


def diagnostics(state: PosteriorState, policy: BoundaryPolicy, previous=None):
    grid = build_grid(state.config)
    logs = np.asarray(state.log_weights)
    weights = np.exp(logs)
    cdf = np.cumsum(weights) / weights.sum()
    tail = (1 - policy.credible_level) / 2
    low, high = (
        float(grid[min(int(np.searchsorted(cdf, q)), len(grid) - 1)]) for q in (tail, 1 - tail)
    )
    mean, _, _ = distribution_moments(state)
    density_logs = logs.copy()
    if state.config.quadrature == "trapezoid":
        density_logs[[0, -1]] += math.log(2)
    mode_index = int(np.argmax(density_logs))
    left = float(np.exp(logsumexp(logs[grid <= grid[0] + policy.edge_band])))
    right = float(np.exp(logsumexp(logs[grid >= grid[-1] - policy.edge_band])))
    mode = float(grid[mode_index])
    flagged = bool(
        left >= policy.mass_threshold
        or right >= policy.mass_threshold
        or mode_index in (0, len(grid) - 1)
        or min(mean - grid[0], grid[-1] - mean) <= policy.distance_threshold
        or min(low - grid[0], grid[-1] - high) <= policy.distance_threshold
    )
    warned = flagged or bool(policy.sticky and previous and previous.get("warning"))
    result = {
        "policy_version": policy.version,
        "config_fingerprint": state.config.fingerprint,
        "answered_count": state.answered_count,
        "left_mass": left,
        "right_mass": right,
        "eap_distance_left": mean - float(grid[0]),
        "eap_distance_right": float(grid[-1]) - mean,
        "mode_distance_left": mode - float(grid[0]),
        "mode_distance_right": float(grid[-1]) - mode,
        "mode_at_endpoint": mode_index in (0, len(grid) - 1),
        "mode_definition": "posterior density, quadrature factors removed",
        "credible_interval": [low, high],
        "credible_level": policy.credible_level,
        "current_warning": flagged,
        "warning": warned,
        "warning_count": int((previous or {}).get("warning_count", 0)) + int(flagged),
        "interpretation": "Conditional mass within the fixed grid; not probability outside it",
    }
    if any(not math.isfinite(x) for x in (left, right, mean, low, high)):
        raise ValueError("Boundary diagnostics failed")
    return result
