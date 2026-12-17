"""Default ASGI entry point; configured callers can import app.factory directly."""

from app.factory import create_app as create_app

app = create_app()
