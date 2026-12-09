from app import __version__
from app.operations.schemas import HealthResponse


def process_health() -> HealthResponse:
    """Process liveness only; does not check cloud services or external systems."""
    return HealthResponse(status="ok", service="iterprep-api", version=__version__)
