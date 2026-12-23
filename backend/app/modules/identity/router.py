from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Request
from fastapi.responses import JSONResponse
from sqlalchemy.orm import Session
from uuid import UUID

from app.core.auth import get_current_user
from app.modules.identity.models import User
from app.modules.identity.rate_limits import (
    enforce_email_request,
    enforce_login_attempt,
    enforce_otp_attempt,
    enforce_registration,
    reset_login_attempts,
    reset_otp_attempts,
)

from app.database.session import get_db
from app.modules.identity.repository import UserRepository

from app.modules.password_reset.service import (
    forgot_password,
    verify_reset_otp_outcome,
    resend_reset_otp,
    reset_password,
)
from app.modules.identity.email_verification_service import (
    verify_email_otp_outcome,
    resend_email_otp,
)
from app.shared.auth_error_codes import (
    RESET_AUTHORIZATION_INVALID,
    OtpVerificationResult,
)
from app.modules.identity.service import (
    register_user_result,
    login_user,
    LoginResult,
    mask_email,
)
from app.core.config import settings
from app.modules.identity.refresh_service import (
    RefreshError,
    issue_refresh_token,
    revoke_refresh_token,
    rotate_refresh_token,
)

from app.modules.identity.schemas import (
    RegisterRequest,
    RegisterResponse,
    RegisterResponseData,
    MeResponse,
    LoginRequest,
    LoginResponse,
    LoginResponseData,
    LogoutRequest,
    LogoutResponse,
    RefreshResponse,
    RefreshTokenData,
    RefreshTokenRequest,
    TokenData,
    UserResponse,
    ForgotPasswordRequest,
    ForgotPasswordResponse,
    VerifyResetOtpRequest,
    VerifyResetOtpResponse,
    ResendResetOtpRequest,
    ResendResetOtpResponse,
    ResetPasswordRequest,
    ResetPasswordResponse,
    VerifyEmailOtpRequest,
    VerifyEmailOtpResponse,
    ResendEmailOtpRequest,
    ResendEmailOtpResponse,
)


router = APIRouter(
    prefix="/auth",
    tags=["Authentication"],
)

_OTP_ERROR_DETAIL = "Invalid or expired verification code."


def _otp_error_response(result: OtpVerificationResult) -> JSONResponse:
    """Return a generic detail plus a specific stable failure code."""
    return JSONResponse(
        status_code=400,
        content={
            "success": False,
            "detail": _OTP_ERROR_DETAIL,
            "message": _OTP_ERROR_DETAIL,
            "code": result.code,
        },
    )


@router.post("/register", response_model=RegisterResponse)
def register(
    request: RegisterRequest,
    http_request: Request,
    db: Session = Depends(get_db),
):
    enforce_registration(
        http_request.client.host if http_request.client else None
    )
    repository = UserRepository(db)

    result = register_user_result(repository, request)
    user = result.user
    user_data = UserResponse.model_validate(user)

    return RegisterResponse(
        success=True,
        message="Account created. Please verify your email to activate your account.",
        data=RegisterResponseData(
            **user_data.model_dump(),
            masked_email=mask_email(user.email),
            delivery_channel="email",
            delivery_status=result.delivery_status,
        ),
    )


@router.post("/login", response_model=LoginResponse)
def login(
    request: LoginRequest,
    db: Session = Depends(get_db),
):
    enforce_login_attempt(request.identifier)

    repository = UserRepository(db)

    result = login_user(repository, request.identifier, request.password)

    # A correct password clears the failure window.
    reset_login_attempts(request.identifier)

    if result.verification_required:
        # Account exists and password is correct, but email is not verified.
        # Return verification_required flag without issuing a token. The
        # delivery_channel and masked_email come from the server so the
        # client displays the registered-email destination, not the
        # login identifier (which may be a mobile number).
        return LoginResponse(
            success=True,
            message="Please verify your email before signing in.",
            data=LoginResponseData(
                access_token="",
                verification_required=True,
                delivery_channel=result.delivery_channel,
                masked_email=result.masked_email,
            ),
        )

    refresh_token = issue_refresh_token(db, result.user.id)

    return LoginResponse(
        success=True,
        message="Login successful.",
        data=LoginResponseData(
            access_token=result.access_token,
            verification_required=False,
            refresh_token=refresh_token,
            expires_in=settings.ACCESS_TOKEN_EXPIRE_MINUTES * 60,
        ),
    )


@router.post("/refresh", response_model=RefreshResponse)
def refresh(
    request: RefreshTokenRequest,
    db: Session = Depends(get_db),
):
    """Rotate a refresh token into a new access + refresh pair.

    The presented token is single-use: a replay (possible theft) revokes
    the whole token family.
    """

    try:
        access_token, refresh_token = rotate_refresh_token(
            db,
            request.refresh_token,
        )
    except RefreshError as exc:
        # Explicit machine-readable code: clients must only end the session
        # for a definitive credential failure, never for infrastructure ones.
        return JSONResponse(
            status_code=401,
            content={
                "success": False,
                "message": "Invalid or expired session. Please sign in again.",
                "code": f"refresh_token_{exc.reason}",
            },
        )

    return RefreshResponse(
        success=True,
        message="Session refreshed.",
        data=RefreshTokenData(
            access_token=access_token,
            refresh_token=refresh_token,
            expires_in=settings.ACCESS_TOKEN_EXPIRE_MINUTES * 60,
        ),
    )


@router.post("/logout", response_model=LogoutResponse)
def logout(
    request: LogoutRequest,
    db: Session = Depends(get_db),
):
    """Revoke the supplied refresh token. Idempotent and unauthenticated:
    the refresh token itself is the credential being discarded."""

    revoke_refresh_token(db, request.refresh_token)

    return LogoutResponse(
        success=True,
        message="Logged out.",
        data={},
    )


@router.post("/forgot-password", response_model=ForgotPasswordResponse)
def forgot_password_endpoint(
    request: ForgotPasswordRequest,
    background_tasks: BackgroundTasks,
    db: Session = Depends(get_db),
):
    enforce_email_request(request.identifier)

    result = forgot_password(
        request.identifier,
        db,
        background_tasks=background_tasks,
    )

    response_data = {
        "status": result["status"],
        "delivery_channel": result["delivery_channel"],
        "delivery_status": result["delivery_status"],
    }

    return ForgotPasswordResponse(
        success=True,
        message=result["detail"],
        data=response_data,
    )


@router.post("/verify-reset-otp", response_model=VerifyResetOtpResponse)
def verify_reset_otp_endpoint(
    request: VerifyResetOtpRequest,
    db: Session = Depends(get_db),
):
    enforce_otp_attempt(request.identifier)

    outcome = verify_reset_otp_outcome(
        identifier=request.identifier,
        otp=request.otp,
        db=db,
    )
    if outcome.data is None:
        return _otp_error_response(outcome)
    reset_otp_attempts(request.identifier)
    result = outcome.data
    return VerifyResetOtpResponse(
        success=True,
        data={
            "reset_authorization": result["reset_authorization"],
            "expires_at": result["expires_at"],
        },
    )


@router.post("/resend-reset-otp", response_model=ResendResetOtpResponse)
def resend_reset_otp_endpoint(
    request: ResendResetOtpRequest,
    background_tasks: BackgroundTasks,
    db: Session = Depends(get_db),
):
    enforce_email_request(request.identifier)

    result = resend_reset_otp(
        identifier=request.identifier,
        db=db,
        background_tasks=background_tasks,
    )

    response_data = {
        "status": result["status"],
        "delivery_channel": result["delivery_channel"],
        "delivery_status": result["delivery_status"],
    }

    return ResendResetOtpResponse(
        success=True,
        message=result["detail"],
        data=response_data,
    )


@router.post("/reset-password", response_model=ResetPasswordResponse)
def reset_password_endpoint(
    request: ResetPasswordRequest,
    db: Session = Depends(get_db),
):
    try:
        result = reset_password(
            reset_token=request.reset_token,
            new_password=request.new_password,
            db=db,
        )
    except ValueError:
        return JSONResponse(
            status_code=400,
            content={
                "success": False,
                "detail": "Invalid or expired reset authorization.",
                "message": "Invalid or expired reset authorization.",
                "code": RESET_AUTHORIZATION_INVALID,
            },
        )
    return ResetPasswordResponse(
        success=True,
        message=result["detail"],
    )


# ============================================================
# EMAIL VERIFICATION (Registration)
# ============================================================


@router.post("/verify-email-otp", response_model=VerifyEmailOtpResponse)
def verify_email_otp_endpoint(
    request: VerifyEmailOtpRequest,
    db: Session = Depends(get_db),
):
    enforce_otp_attempt(request.identifier)

    outcome = verify_email_otp_outcome(
        identifier=request.identifier,
        otp=request.otp,
        db=db,
    )
    if outcome.data is None:
        return _otp_error_response(outcome)
    reset_otp_attempts(request.identifier)
    result = outcome.data
    # Verification signs the user in: issue the same complete session as
    # login (access + rotating refresh token), never a bare access token.
    refresh_token = issue_refresh_token(db, UUID(result["user_id"]))
    return VerifyEmailOtpResponse(
        success=True,
        message="Email verified successfully. You are now signed in.",
        data={
            "user_id": result["user_id"],
            "email": result["email"],
            "access_token": result["access_token"],
            "refresh_token": refresh_token,
            "expires_in": settings.ACCESS_TOKEN_EXPIRE_MINUTES * 60,
            "token_type": result["token_type"],
        },
    )


@router.post("/resend-email-otp", response_model=ResendEmailOtpResponse)
def resend_email_otp_endpoint(
    request: ResendEmailOtpRequest,
    background_tasks: BackgroundTasks,
    db: Session = Depends(get_db),
):
    enforce_email_request(request.identifier)

    result = resend_email_otp(
        identifier=request.identifier,
        db=db,
        background_tasks=background_tasks,
    )

    response_data = {
        "status": result["status"],
        "delivery_channel": result["delivery_channel"],
        "delivery_status": result["delivery_status"],
    }

    return ResendEmailOtpResponse(
        success=True,
        message=result["message"],
        data=response_data,
    )


@router.get("/me", response_model=MeResponse)
def get_me(
    current_user: User = Depends(get_current_user),
):
    return MeResponse(
        success=True,
        message="User retrieved successfully.",
        data=UserResponse.model_validate(current_user),
    )
