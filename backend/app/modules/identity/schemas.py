from typing import Annotated, Any
from uuid import UUID

from pydantic import (
    AliasChoices,
    BaseModel,
    ConfigDict,
    EmailStr,
    Field,
    field_validator,
)

from app.shared.responses import ApiResponse

# Email-or-mobile identifier for OTP endpoints. The JSON key `email` is
# still accepted for backward compatibility with existing clients.
IdentifierField = Annotated[
    str,
    Field(
        min_length=1,
        max_length=255,
        validation_alias=AliasChoices("identifier", "email"),
    ),
]


def validate_password_size(value: str) -> str:
    """Reject passwords bcrypt cannot represent (>72 UTF-8 bytes)."""
    from app.modules.identity.security import password_size_error

    error = password_size_error(value)
    if error:
        raise ValueError(error)
    return value


# ============================================================
# REGISTER
# ============================================================


class RegisterRequest(BaseModel):

    full_name: str = Field(
        ...,
        min_length=3,
        max_length=100,
    )

    mobile: str = Field(
        ...,
        min_length=10,
        max_length=10,
        pattern=r"^\d{10}$",
    )

    email: EmailStr

    password: str = Field(
        ...,
        min_length=8,
        max_length=128,
    )

    @field_validator("password")
    @classmethod
    def validate_password(
        cls,
        value: str,
    ) -> str:
        return validate_password_size(value)

    @field_validator("full_name")
    @classmethod
    def validate_full_name(
        cls,
        value: str,
    ) -> str:

        value = value.strip()

        if not value:
            raise ValueError(
                "Full name cannot be empty."
            )

        return value

    @field_validator("mobile")
    @classmethod
    def normalize_mobile(
        cls,
        value: str,
    ) -> str:

        return value.strip()

    @field_validator("email")
    @classmethod
    def normalize_email(
        cls,
        value: EmailStr,
    ) -> EmailStr:

        return value.lower()


# ============================================================
# LOGIN
# ============================================================


class LoginRequest(BaseModel):

    identifier: str = Field(
        ...,
        min_length=1,
        max_length=255,
    )

    password: str = Field(
        ...,
        min_length=1,
        max_length=128,
    )

    @field_validator("identifier")
    @classmethod
    def normalize_identifier(
        cls,
        value: str,
    ) -> str:

        return value.strip().lower()


# ============================================================
# USER RESPONSE
# ============================================================


class UserResponse(BaseModel):

    model_config = ConfigDict(
        from_attributes=True,
    )

    id: UUID

    full_name: str

    mobile: str

    email: EmailStr

    is_active: bool

    is_email_verified: bool | None = None


# ============================================================
# TOKEN DATA
# ============================================================


class RegisterResponseData(UserResponse):
    """Registration payload with delivery metadata for the new account."""

    masked_email: str | None = None
    delivery_channel: str = "email"
    delivery_status: str | None = None


class TokenData(BaseModel):

    access_token: str

    token_type: str = "bearer"


# ============================================================
# FORGOT PASSWORD
# ============================================================


class ForgotPasswordRequest(BaseModel):
    identifier: str = Field(
        ...,
        min_length=1,
        max_length=255,
    )

    @field_validator("identifier")
    @classmethod
    def normalize_identifier(
        cls,
        value: str,
    ) -> str:
        return value.strip().lower()


class ForgotPasswordResponse(BaseModel):
    success: bool
    message: str
    data: dict[str, Any] # Changed from dict[str, str] to dict[str, Any] to accommodate optional keys


# ============================================================
# VERIFY RESET OTP
# ============================================================


class VerifyResetOtpRequest(BaseModel):
    identifier: IdentifierField
    otp: str = Field(..., min_length=6, max_length=6, pattern=r'^\d{6}$')


class VerifyResetOtpResponse(BaseModel):
    success: bool
    data: dict[str, str]


# ============================================================
# RESEND RESET OTP
# ============================================================


class ResendResetOtpRequest(BaseModel):
    identifier: IdentifierField


class ResendResetOtpResponse(BaseModel):
    success: bool
    message: str
    data: dict[str, str]


# ============================================================
# RESET PASSWORD
# ============================================================


class ResetPasswordRequest(BaseModel):
    reset_token: str
    new_password: str = Field(..., min_length=8, max_length=128)

    @field_validator("new_password")
    @classmethod
    def validate_new_password(cls, value: str) -> str:
        return validate_password_size(value)


class ResetPasswordResponse(BaseModel):
    success: bool
    message: str


# ============================================================
# VERIFY EMAIL OTP (Registration)
# ============================================================


class VerifyEmailOtpRequest(BaseModel):
    identifier: IdentifierField
    otp: str = Field(..., min_length=6, max_length=6, pattern=r"^\d{6}$")


class VerifyEmailOtpResponse(BaseModel):
    success: bool
    message: str
    # Mixed values: identifiers/strings plus numeric expires_in.
    data: dict[str, object]


# ============================================================
# RESEND EMAIL OTP (Registration)
# ============================================================


class ResendEmailOtpRequest(BaseModel):
    identifier: IdentifierField


class ResendEmailOtpResponse(BaseModel):
    success: bool
    message: str
    data: dict[str, str]


# ============================================================
# LOGIN RESPONSE (may include verification_required flag)
# ============================================================


class LoginResponseData(BaseModel):
    access_token: str
    token_type: str = "bearer"
    verification_required: bool = False
    delivery_channel: str | None = None
    masked_email: str | None = None
    # Present when a session was actually issued (not on verification
    # required responses). Opaque; rotated on every refresh.
    refresh_token: str | None = None
    expires_in: int | None = None


# ============================================================
# REFRESH / LOGOUT
# ============================================================


class RefreshTokenRequest(BaseModel):
    refresh_token: str = Field(min_length=20, max_length=512)


class RefreshTokenData(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int


class LogoutRequest(BaseModel):
    refresh_token: str | None = Field(default=None, max_length=512)


# ============================================================
# API RESPONSES
# ============================================================


RegisterResponse = ApiResponse[RegisterResponseData]

MeResponse = ApiResponse[UserResponse]

LoginResponse = ApiResponse[LoginResponseData]

RefreshResponse = ApiResponse[RefreshTokenData]

LogoutResponse = ApiResponse[dict[str, str]]