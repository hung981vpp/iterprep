"""Serve the built Admin release on loopback with gzip, SPA fallback and safe cache headers.

Run with backend/.venv/Scripts/python.exe; this does not expose backend credentials.
Build with scripts/build-admin.ps1 -Target local before starting.
"""

import argparse
import re
import socket
from pathlib import Path

import uvicorn
from fastapi import FastAPI
from starlette.exceptions import HTTPException
from starlette.middleware.gzip import GZipMiddleware
from starlette.staticfiles import StaticFiles

ROOT = Path(__file__).resolve().parents[1] / "admin_web/build/web-local"


class AdminReleaseFiles(StaticFiles):
    async def get_response(self, path, scope):
        if any(part.startswith(".") for part in Path(path).parts if part != "."):
            raise HTTPException(404)
        try:
            response = await super().get_response(path, scope)
        except HTTPException as error:
            if error.status_code != 404 or Path(path).suffix:
                raise
            # Extensionless deep links (including OAuth callback) use the SPA entrypoint.
            response = await super().get_response("index.html", scope)
            path = "index.html"
        hashed = bool(re.search(r"\.[0-9a-f]{8,64}\.", Path(path).name))
        response.headers["Cache-Control"] = (
            "public, max-age=31536000, immutable" if hashed else "no-cache"
        )
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["Vary"] = "Accept-Encoding"
        if "etag" in response.headers:
            # Gzip and identity have equivalent content but different representation bytes.
            response.headers["ETag"] = "W/" + response.headers["ETag"].removeprefix(
                "W/"
            )
        return response


def create_app():
    app = FastAPI(openapi_url=None, docs_url=None, redoc_url=None)
    app.add_middleware(GZipMiddleware, minimum_size=1024, compresslevel=6)
    app.mount("/", AdminReleaseFiles(directory=ROOT, html=True))
    return app


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8081)
    args = parser.parse_args()
    if not (ROOT / "index.html").is_file():
        parser.error(
            "Run scripts/build-admin.ps1 -Target local; build/web-local/index.html is missing."
        )
    listeners = []
    try:
        # Bind both loopbacks so localhost never waits for IPv6-to-IPv4 fallback.
        # No listener is exposed on LAN addresses.
        for family, address in (
            (socket.AF_INET, "127.0.0.1"),
            (socket.AF_INET6, "::1"),
        ):
            listener = socket.socket(family, socket.SOCK_STREAM)
            listeners.append(listener)
            if family == socket.AF_INET6:
                listener.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1)
            listener.bind((address, args.port))
            listener.listen(socket.SOMAXCONN)
            listener.setblocking(False)
        # OAuth callbacks can carry a short-lived code in the query string.
        uvicorn.Server(
            uvicorn.Config(create_app(), log_level="info", access_log=False)
        ).run(sockets=listeners)
    finally:
        for listener in listeners:
            listener.close()


if __name__ == "__main__":
    main()
