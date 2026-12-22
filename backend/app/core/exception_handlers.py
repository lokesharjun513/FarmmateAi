from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse

from app.core.timezone_utils import TimezoneResolutionError
from app.modules.ai_engine.providers.ai_provider import (
    AIProviderAuthenticationError,
    AIProviderError,
    AIProviderPaymentRequiredError,
    AIProviderRateLimitError,
)
from app.shared.auth_error_codes import (
    EMAIL_ALREADY_EXISTS,
    INVALID_CREDENTIALS,
    MOBILE_ALREADY_EXISTS,
    UNAUTHORIZED,
    VALIDATION_ERROR,
)
from app.shared.exceptions import (
    ActivityNotFoundError,
    CropSeasonDeletionConflictError,
    CropSeasonNotFoundError,
    EmailAlreadyExistsError,
    FarmAccessDeniedError,
    FarmDeletionConflictError,
    FarmerProfileAlreadyExistsError,
    FarmerProfileNotFoundError,
    FarmNotFoundError,
    FarmTimezoneUnresolvedError,
    InvalidCredentialsError,
    MobileAlreadyExistsError,
    ScheduleConflictError,
    UnauthorizedError,
    ValidationError,
    WeatherServiceError,
)


def register_exception_handlers(app: FastAPI) -> None:

    @app.exception_handler(EmailAlreadyExistsError)
    async def email_exists_exception_handler(
        request: Request,
        exc: EmailAlreadyExistsError,
    ):
        return JSONResponse(
            status_code=409,
            content={
                "success": False,
                "message": "Email already exists.",
                "code": EMAIL_ALREADY_EXISTS,
                "errors": [],
            },
        )

    @app.exception_handler(MobileAlreadyExistsError)
    async def mobile_exists_exception_handler(
        request: Request,
        exc: MobileAlreadyExistsError,
    ):
        return JSONResponse(
            status_code=409,
            content={
                "success": False,
                "message": "Mobile number already exists.",
                "code": MOBILE_ALREADY_EXISTS,
                "errors": [],
            },
        )

    @app.exception_handler(InvalidCredentialsError)
    async def invalid_credentials_exception_handler(
        request: Request,
        exc: InvalidCredentialsError,
    ):
        return JSONResponse(
            status_code=401,
            content={
                "success": False,
                "message": "Invalid email/mobile or password.",
                "code": INVALID_CREDENTIALS,
                "errors": [],
            },
        )

    @app.exception_handler(UnauthorizedError)
    async def unauthorized_exception_handler(
        request: Request,
        exc: UnauthorizedError,
    ):
        return JSONResponse(
            status_code=401,
            content={
                "success": False,
                "message": "Authentication required.",
                "code": UNAUTHORIZED,
                "errors": [],
            },
        )

    @app.exception_handler(FarmerProfileAlreadyExistsError)
    async def farmer_profile_exists_exception_handler(
        request: Request,
        exc: FarmerProfileAlreadyExistsError,
    ):
        return JSONResponse(
            status_code=409,
            content={
                "success": False,
                "message": "Farmer profile already exists.",
                "errors": [],
            },
        )

    @app.exception_handler(FarmerProfileNotFoundError)
    async def farmer_profile_not_found_exception_handler(
        request: Request,
        exc: FarmerProfileNotFoundError,
    ):
        return JSONResponse(
            status_code=404,
            content={
                "success": False,
                "message": "Farmer profile not found.",
                "errors": [],
            },
        )

    @app.exception_handler(FarmNotFoundError)
    async def farm_not_found_exception_handler(
        request: Request,
        exc: FarmNotFoundError,
    ):
        return JSONResponse(
            status_code=404,
            content={
                "success": False,
                "message": "Farm not found.",
                "errors": [],
            },
        )

    @app.exception_handler(FarmAccessDeniedError)
    async def farm_access_denied_exception_handler(
        request: Request,
        exc: FarmAccessDeniedError,
    ):
        return JSONResponse(
            status_code=403,
            content={
                "success": False,
                "message": "Access denied.",
                "errors": [],
            },
        )

    @app.exception_handler(FarmDeletionConflictError)
    async def farm_deletion_conflict_exception_handler(
        request: Request,
        exc: FarmDeletionConflictError,
    ):
        return JSONResponse(
            status_code=409,
            content={
                "success": False,
                "message": str(exc),
                "errors": [],
            },
        )

    @app.exception_handler(CropSeasonNotFoundError)
    async def crop_season_not_found_exception_handler(
        request: Request,
        exc: CropSeasonNotFoundError,
    ):
        return JSONResponse(
            status_code=404,
            content={
                "success": False,
                "message": "Crop season not found.",
                "errors": [],
            },
        )

    @app.exception_handler(CropSeasonDeletionConflictError)
    async def crop_season_deletion_conflict_exception_handler(
        request: Request,
        exc: CropSeasonDeletionConflictError,
    ):
        return JSONResponse(
            status_code=409,
            content={
                "success": False,
                "message": str(exc),
                "errors": [],
            },
        )

    @app.exception_handler(ActivityNotFoundError)
    async def activity_not_found_exception_handler(
        request: Request,
        exc: ActivityNotFoundError,
    ):
        return JSONResponse(
            status_code=404,
            content={
                "success": False,
                "message": "Activity not found.",
                "errors": [],
            },
        )

    @app.exception_handler(FarmTimezoneUnresolvedError)
    async def farm_timezone_unresolved_exception_handler(
        request: Request,
        exc: FarmTimezoneUnresolvedError,
    ):
        # Stable code so the mobile client can offer a farm-location
        # correction action instead of parsing the message text.
        return JSONResponse(
            status_code=400,
            content={
                "success": False,
                "message": str(exc),
                "code": "farm_timezone_unresolved",
                "errors": [],
            },
        )

    @app.exception_handler(ScheduleConflictError)
    async def schedule_conflict_exception_handler(
        request: Request,
        exc: ScheduleConflictError,
    ):
        return JSONResponse(
            status_code=409,
            content={
                "success": False,
                "message": str(exc),
                "code": "schedule_conflict",
                "errors": [],
            },
        )

    @app.exception_handler(ValidationError)
    async def validation_exception_handler(
        request: Request,
        exc: ValidationError,
    ):        return JSONResponse(
            status_code=400,
            content={
                "success": False,
                "message": str(exc),
                "code": VALIDATION_ERROR,
                "errors": [],
            },
        )

    @app.exception_handler(AIProviderRateLimitError)
    async def ai_provider_rate_limit_exception_handler(
        request: Request,
        exc: AIProviderRateLimitError,
    ):
        return JSONResponse(
            status_code=429,
            content={
                "success": False,
                "message": (
                    "Too many AI requests. Please wait a moment "
                    "and try again."
                ),
                "errors": [],
            },
        )

    @app.exception_handler(AIProviderPaymentRequiredError)
    @app.exception_handler(AIProviderAuthenticationError)
    async def ai_provider_unavailable_exception_handler(
        request: Request,
        exc: AIProviderError,
    ):
        # Billing/credential details are operational information, never
        # exposed to the mobile client.
        return JSONResponse(
            status_code=502,
            content={
                "success": False,
                "message": (
                    "AI service is temporarily unavailable. "
                    "Please try again."
                ),
                "errors": [],
            },
        )

    @app.exception_handler(AIProviderError)
    async def ai_provider_exception_handler(
        request: Request,
        exc: AIProviderError,
    ):
        return JSONResponse(
            status_code=502,
            content={
                "success": False,
                "message": (
                    "AI service is temporarily unavailable. "
                    "Please try again."
                ),
                "errors": [],
            },
        )

    @app.exception_handler(WeatherServiceError)
    async def weather_service_exception_handler(
        request: Request,
        exc: WeatherServiceError,
    ):
        return JSONResponse(
            status_code=503,
            content={
                "success": False,
                "message": (
                    "Weather service is temporarily unavailable. "
                    "Please try again later."
                ),
                "errors": [],
            },
        )

    @app.exception_handler(TimezoneResolutionError)
    async def timezone_resolution_exception_handler(
        request: Request,
        exc: TimezoneResolutionError,
    ):
        return JSONResponse(
            status_code=500,
            content={
                "success": False,
                "message": (
                    "Farm timezone could not be resolved. "
                    "Please update the farm location."
                ),
                "errors": [],
            },
        )