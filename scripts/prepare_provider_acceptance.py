"""Offline-only A6 requirements exporter. No .env, credential, DB or network access."""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))

from app.agents.provider_configuration.acceptance import main  # noqa: E402

if __name__ == "__main__":
    raise SystemExit(main())
