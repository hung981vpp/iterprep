"""Context-scoped suppression of sensitive HTTPCore 1.0.9 trace records.

Source-logger filters run before any handler (including root/QueueHandler). They
are installed once, never by changing logger levels during a request. Other
HTTPCore users outside the A1 context retain their existing logging behavior.
"""

import logging
from contextlib import contextmanager
from contextvars import ContextVar

_ACTIVE = ContextVar("iterprep_a1_httpcore_scope", default=False)
# Audited synchronous pinned 1.0.9 loggers; HTTP/2/proxy/SOCKS are disabled but
# filtered as defense in depth. A dependency upgrade must repeat this audit.
CORE_LOGGERS = (
    "httpcore.connection",
    "httpcore.http11",
    "httpcore.http2",
    "httpcore.proxy",
    "httpcore.socks",
)
LOGGER = logging.getLogger("app.agents.provider_transport")
SAFE_CODES = frozenset(
    {
        "provider_timeout",
        "provider_busy",
        "provider_policy_mismatch",
        "provider_destination_mismatch",
        "credential_binding_mismatch",
        "invalid_credentials",
        "credentials_required",
        "credentials_prohibited",
        "vendor_credentials_required",
        "vendor_credentials_prohibited",
        "provider_tls_policy",
        "provider_tls_required",
        "provider_peer_mismatch",
        "provider_tls",
        "provider_connection",
        "provider_dns_busy",
        "provider_dns_error",
        "provider_dns_rejected",
        "provider_request_too_large",
        "provider_headers_too_large",
        "provider_response_too_large",
        "provider_protocol",
        "provider_redirect",
        "provider_compressed_response",
        "provider_content_type",
        "provider_invalid_structure",
        "provider_auth",
        "provider_quota",
        "provider_rate_limit",
        "provider_server",
        "provider_unsupported_capability",
        "provider_request",
    }
)


class _CoreTraceFilter(logging.Filter):
    def filter(self, record):
        # Drop the record, including args/exception/trace metadata, at its source.
        # Redacting the formatted text alone would leave raw values on LogRecord.
        return not _ACTIVE.get()


_FILTER = _CoreTraceFilter()
for _name in CORE_LOGGERS:
    logging.getLogger(_name).addFilter(_FILTER)


@contextmanager
def protected_trace_scope():
    token = _ACTIVE.set(True)
    try:
        yield
    finally:
        _ACTIVE.reset(token)


def diagnostic(event: str, correlation_id: str, adapter: str, code: str | None = None):
    # No upstream headers/IDs, URLs, reason phrases, exception repr or bodies.
    LOGGER.debug(
        "provider_transport_%s",
        event,
        extra={
            "internal_correlation_id": correlation_id,
            "adapter": adapter,
            "error_code": code if code in SAFE_CODES else ("provider_error" if code else None),
        },
    )
