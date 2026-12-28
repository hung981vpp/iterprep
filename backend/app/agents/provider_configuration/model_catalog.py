"""Ephemeral model-name lookup, independent of inference admission and evidence."""

import threading

from app.agents.provider import ProviderError
from app.agents.provider_transport.contracts import SecurityPolicy, SecurityPolicyRef
from app.agents.provider_transport.transport import SecureTransport

from .crypto import ControlError


class ModelCatalogReader:
    def __init__(self):
        self.slots = threading.BoundedSemaphore(1)

    def __call__(self, policy, request):
        # Bound concurrent setup lookups per worker. No queue, cache or hidden retries.
        if not self.slots.acquire(blocking=False):
            raise ControlError("provider_busy", 429)
        try:
            transport_policy = SecurityPolicy(
                ref=SecurityPolicyRef(
                    id=policy.id,
                    version=policy.version,
                    sha256=request["policy_sha256"],
                    environment=policy.environment,
                ),
                allowed_base_urls=policy.allowed_base_urls,
                limits=policy.limits,
                denied_networks=policy.denied_networks,
            )
            return SecureTransport(transport_policy).models(request["base_url"], request["bearer"])
        except ProviderError as e:
            raise ControlError(e.code, 422 if e.code == "invalid_credentials" else 502) from None
        finally:
            self.slots.release()
