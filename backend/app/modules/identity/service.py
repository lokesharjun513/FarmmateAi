from app.modules.identity.jwt import create_access_token
from app.modules.identity.models import User
from app.modules.identity.repository import UserRepository
from app.modules.identity.schemas import RegisterRequest
from app.modules.identity.security import (
    hash_password,
    verify_password,
)
from app.modules.identity.email_verification_service import (
    RegistrationResult,
    register_user_with_email_verification_result,
)

from app.shared.exceptions import (
    EmailAlreadyExistsError,
    InvalidCredentialsError,
    MobileAlreadyExistsError,
)


# A valid bcrypt hash of a throwaway value. Used only to equalize the
# response time between "unknown identifier" and "wrong password".
_DUMMY_PASSWORD_HASH = (
    "$2b$12$6NWNLLPKyeGKhPotmhecMerEbUMEE3Rp8NuNvQKPpR7NYC69aSpV."
)


# ============================================================
# REGISTER USER
# ============================================================


def register_user_result(
    repository: UserRepository,
    request: RegisterRequest,
) -> RegistrationResult:
    """Register a user and return the delivery outcome as well."""
    return register_user_with_email_verification_result(repository, request)


def register_user(
    repository: UserRepository,
    request: RegisterRequest,
) -> User:
    """
    Register a new user account with mandatory email verification.

    The account is created in an inactive, unverified state. An email
    verification OTP is sent to the user's email address. The account
    cannot be used for authentication until the email is verified.

    Farmer profile creation is handled separately by the
    farmer/onboarding workflow.

    Raises:
        EmailAlreadyExistsError: If email is already registered.
        MobileAlreadyExistsError: If mobile is already registered.
    """
    return register_user_result(repository, request).user


# ============================================================
# LOGIN USER
# ============================================================


def mask_email(email: str) -> str:
    """Mask an email for display, e.g. user@example.com -> us***@example.com.

    Only the local part is masked; the domain stays visible so the user
    can recognise their own address. Non-email strings are returned
    unchanged (never fabricate a destination).
    """
    local, sep, domain = email.partition("@")
    if not sep or not domain:
        return email
    if len(local) <= 1:
        masked_local = "*" * max(len(local), 1)
    elif len(local) == 2:
        masked_local = local[0] + "*"
    else:
        masked_local = local[:2] + "*" * (len(local) - 2)
    return f"{masked_local}@{domain}"


class LoginResult:
    """Result of a login attempt.

    Attributes:
        access_token: JWT access token (None if verification required).
        verification_required: True if email verification is pending.
        delivery_channel: "email" when verification is required.
        masked_email: Server-masked registered email for display when
            verification is required.
        user: The authenticated User (None if credentials invalid).
    """

    def __init__(
        self,
        *,
        access_token: str | None = None,
        verification_required: bool = False,
        delivery_channel: str | None = None,
        masked_email: str | None = None,
        user: User | None = None,
    ):
        self.access_token = access_token
        self.verification_required = verification_required
        self.delivery_channel = delivery_channel
        self.masked_email = masked_email
        self.user = user


def login_user(
    repository: UserRepository,
    identifier: str,
    password: str,
) -> LoginResult:
    """
    Authenticate a user using email or mobile.

    Returns:
        LoginResult with access_token if authentication succeeds and
        email is verified. If email is not verified, verification_required
        is True and no token is issued.

    Raises:
        InvalidCredentialsError:
            When the credentials are invalid or the account
            is inactive/disabled.
    """

    # --------------------------------------------------------
    # Normalize identifier.
    #
    # Email is case-insensitive.
    # Mobile is stored in normalized form.
    # --------------------------------------------------------

    identifier = identifier.strip().lower()

    # --------------------------------------------------------
    # Find user by email or mobile.
    # --------------------------------------------------------

    user = repository.get_by_identifier(identifier)

    # --------------------------------------------------------
    # Do not reveal whether the identifier exists.
    #
    # Both invalid identifier and invalid password return
    # the same authentication error.
    # --------------------------------------------------------

    if not user:
        # Perform a dummy bcrypt comparison so an unknown identifier costs
        # roughly the same as a wrong password (no timing oracle for
        # account existence).
        verify_password(password, _DUMMY_PASSWORD_HASH)
        raise InvalidCredentialsError()

    # --------------------------------------------------------
    # Verify password against stored password hash.
    # --------------------------------------------------------

    if not verify_password(
        password,
        user.password_hash,
    ):
        raise InvalidCredentialsError()

    # --------------------------------------------------------
    # Administratively suspended accounts are rejected before the
    # verification branch so the response never confirms that the
    # account exists or needs verification.
    # --------------------------------------------------------

    if user.is_suspended:
        raise InvalidCredentialsError()

    # Accounts marked for deletion must not authenticate while the
    # deletion is being coordinated.
    if getattr(user, "deletion_pending_at", None) is not None:
        raise InvalidCredentialsError()

    # --------------------------------------------------------
    # Check email verification status.
    # Accounts created before mandatory verification may have
    # is_email_verified = NULL; treat them as verified for
    # backward compatibility.
    # --------------------------------------------------------

    if user.is_email_verified is False:
        # The OTP is delivered to the account's registered email, never to
        # the identifier used to sign in. Return a server-masked version of
        # that registered email so the client can display the real
        # destination without ever seeing (or trusting) a client-supplied
        # replacement address.
        has_valid_email = bool(user.email and "@" in user.email)
        return LoginResult(
            access_token=None,
            verification_required=True,
            delivery_channel="email",
            masked_email=mask_email(user.email) if has_valid_email else None,
            user=user,
        )

    # --------------------------------------------------------
    # Reject disabled accounts (only after verification check,
    # so unverified accounts get the verification_required
    # response rather than a generic invalid-credentials error).
    # --------------------------------------------------------

    if not user.is_active:
        raise InvalidCredentialsError()

    # --------------------------------------------------------
    # Generate access token.
    # --------------------------------------------------------

    return LoginResult(
        access_token=create_access_token(str(user.id)),
        verification_required=False,
        user=user,
    )
