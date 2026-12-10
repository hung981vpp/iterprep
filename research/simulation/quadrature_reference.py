"""Independent adaptive integration reference, used only for validation, not simulation scoring."""

import math
from collections.abc import Sequence

from scipy.integrate import quad
from scipy.optimize import minimize_scalar


def reference_moments(
    responses: Sequence[tuple[float, int]],
    *,
    lower: float = -5,
    upper: float = 5,
    prior_mean: float = 0,
    prior_sd: float = 1,
    information_b: float = 0,
) -> dict[str, float]:
    # Independent scalar math implementation; does not import any engine function or grid.
    def log_likelihood(theta: float, b: float, answer: int) -> float:
        x = (theta - b) if answer else (b - theta)
        return -math.log1p(math.exp(-x)) if x >= 0 else x - math.log1p(math.exp(x))

    anchor = (lower + upper) / 2
    offsets = [log_likelihood(anchor, b, u) for b, u in responses]

    def kernel(theta: float) -> float:
        return -0.5 * ((theta - prior_mean) / prior_sd) ** 2 + math.fsum(
            log_likelihood(theta, b, u) - offset for (b, u), offset in zip(responses, offsets)
        )

    peak = minimize_scalar(lambda x: -kernel(x), bounds=(lower, upper), method="bounded")
    shift = max(kernel(peak.x), kernel(lower), kernel(upper))
    errors = []

    def integrate(function):
        result, error = quad(
            lambda x: function(x) * math.exp(kernel(x) - shift),
            lower,
            upper,
            epsabs=1e-12,
            epsrel=1e-12,
            limit=250,
        )
        errors.append(error)
        return result

    mass = integrate(lambda x: 1)
    mean = integrate(lambda x: x) / mass
    variance = integrate(lambda x: (x - mean) ** 2) / mass

    def information(theta):
        z = math.exp(-abs(theta - information_b))
        return z / (1 + z) ** 2

    return {
        "eap": mean,
        "variance": variance,
        "sd": math.sqrt(variance),
        "expected_information": integrate(information) / mass,
        "quad_max_abs_error_estimate": max(errors),
    }
