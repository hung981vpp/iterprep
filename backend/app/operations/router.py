from fastapi import APIRouter

from app.operations.schemas import HealthResponse
from app.operations.service import process_health

router = APIRouter(tags=["health"])


@router.get("/health", response_model=HealthResponse)
def health() -> HealthResponse:
    return process_health()
