"""TLS context policy without implicit environment-driven session-key logging."""

import ssl

import certifi

from app.agents.provider import ProviderError


def validate_context(context: ssl.SSLContext) -> None:
    if (
        not context.check_hostname
        or context.verify_mode != ssl.CERT_REQUIRED
        or context.minimum_version < ssl.TLSVersion.TLSv1_2
        or context.keylog_filename is not None
    ):
        raise ProviderError("provider_tls_policy")


def client_context() -> ssl.SSLContext:
    # create_default_context reads SSLKEYLOGFILE. Construct the equivalent strict
    # client context explicitly, with certifi roots and no ambient key-log setup.
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.verify_mode = ssl.CERT_REQUIRED
    context.check_hostname = True
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.verify_flags |= ssl.VERIFY_X509_STRICT | ssl.VERIFY_X509_PARTIAL_CHAIN
    context.load_verify_locations(cafile=certifi.where())
    validate_context(context)
    return context
