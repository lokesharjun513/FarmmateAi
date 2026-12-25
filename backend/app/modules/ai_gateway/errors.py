"""Gateway error taxonomy.

Every upstream failure is classified once, here, so routing/fallback
logic never parses HTTP details ad hoc. Error messages never contain
credentials, URLs with secrets, prompts or response bodies.
"""

from __future__ import annotations


class GatewayError(RuntimeError):
    category = "gateway"
    status_code: int | None = None
    retryable = False

    def __init__(
        self,
        message: str,
        *,
        status_code: int | None = None,
        retry_after: float | None = None,
    ) -> None:
        super().__init__(message)
        if status_code is not None:
            self.status_code = status_code
        self.retry_after = retry_after
        self.upstream = {}


AVAILABILITY_HOLDS = frozenset({"account_restricted", "retired", "quarantined"})


class GatewayRateLimitError(GatewayError):
    category = "rate_limit"
    status_code = 429
    retryable = True


class GatewayAuthenticationError(GatewayError):
    category = "authentication"


class GatewayPaymentRequiredError(GatewayError):
    category = "payment_required"
    status_code = 402


class GatewayInvalidRequestError(GatewayError):
    category = "invalid_request"


class GatewayModelNotFoundError(GatewayError):
    category = "model_not_found"
    status_code = 404


class GatewayAccountRestrictedError(GatewayModelNotFoundError):
    category = "account_restricted"


class GatewayModelRetiredError(GatewayModelNotFoundError):
    category = "retired"


class GatewayServerError(GatewayError):
    category = "server"
    retryable = True


class GatewayTimeoutError(GatewayError):
    category = "timeout"
    retryable = True


class GatewayConnectionError(GatewayError):
    category = "connection"
    retryable = True


class GatewayEmptyResponseError(GatewayError):
    category = "empty_response"
    retryable = True


class GatewayInvalidResponseError(GatewayError):
    category = "invalid_response"
    retryable = True


class GatewaySafetyRefusalError(GatewayError):
    """Upstream refused on safety grounds. Must never be bypassed by
    silently retrying the same request against another model."""

    category = "safety_refusal"


class GatewayNoEligibleModelsError(GatewayError):
    category = "no_eligible_models"


class GatewayQueueTimeoutError(GatewayError):
    category = "queue_timeout"


class GatewayQueueFullError(GatewayError):
    category = "queue_full"


class GatewayConfigurationError(GatewayError):
    category = "configuration"
