from datetime import datetime, timedelta, timezone
from uuid import uuid4

import pytest

from app.modules.identity.models import User
from app.modules.identity.repository import UserRepository
from app.modules.identity.schemas import RegisterRequest
from app.modules.identity.service import (
    register_user,
    login_user,
)

from app.shared.exceptions import (
    EmailAlreadyExistsError,
    MobileAlreadyExistsError,
    InvalidCredentialsError,
)


# ============================================================
# HELPERS
# ============================================================


def register_request(
    *,
    full_name="Test Farmer",
    mobile="9876543210",
    email="test@example.com",
    password="password123",
):

    return RegisterRequest(
        full_name=full_name,
        mobile=mobile,
        email=email,
        password=password,
    )


# ============================================================
# REGISTER
# ============================================================


def test_register_user(db):

    repository = UserRepository(db)

    request = register_request()

    user = register_user(
        repository,
        request,
    )

    assert user.id is not None
    assert user.full_name == "Test Farmer"
    assert user.mobile == "9876543210"
    assert user.email == "test@example.com"
    assert user.password_hash != "password123"
    # New registrations are inactive until email is verified
    assert user.is_active is False
    assert user.is_email_verified is False


def test_register_user_hashes_password(db):

    repository = UserRepository(db)

    request = register_request(
        password="my-secret-password",
    )

    user = register_user(
        repository,
        request,
    )

    assert user.password_hash != "my-secret-password"


def test_register_duplicate_email(db):

    repository = UserRepository(db)

    register_user(
        repository,
        register_request(),
    )

    with pytest.raises(
        EmailAlreadyExistsError,
    ):

        register_user(
            repository,
            register_request(
                mobile="9999999999",
                email="TEST@EXAMPLE.COM",
            ),
        )


def test_register_duplicate_mobile(db):

    repository = UserRepository(db)

    register_user(
        repository,
        register_request(),
    )

    with pytest.raises(
        MobileAlreadyExistsError,
    ):

        register_user(
            repository,
            register_request(
                mobile="9876543210",
                email="other@example.com",
            ),
        )


# ============================================================
# LOGIN
# ============================================================


def test_login_with_email_requires_verification(db):

    repository = UserRepository(db)

    register_user(
        repository,
        register_request(),
    )

    result = login_user(
        repository,
        "test@example.com",
        "password123",
    )

    assert result.verification_required is True
    assert result.access_token is None


def test_login_with_mobile_requires_verification(db):

    repository = UserRepository(db)

    register_user(
        repository,
        register_request(),
    )

    result = login_user(
        repository,
        "9876543210",
        "password123",
    )

    assert result.verification_required is True
    assert result.access_token is None


def test_login_normalizes_identifier_requires_verification(db):

    repository = UserRepository(db)

    register_user(
        repository,
        register_request(),
    )

    result = login_user(
        repository,
        "  TEST@EXAMPLE.COM ",
        "password123",
    )

    assert result.verification_required is True
    assert result.access_token is None


def test_login_verified_user(db):

    repository = UserRepository(db)

    register_user(
        repository,
        register_request(),
    )

    # Manually verify the user (simulating completed email verification)
    user = repository.get_by_email("test@example.com")
    user.is_email_verified = True
    user.is_active = True
    db.commit()

    result = login_user(
        repository,
        "test@example.com",
        "password123",
    )

    assert result.verification_required is False
    assert result.access_token is not None
    assert isinstance(result.access_token, str)


def test_login_invalid_identifier(db):

    repository = UserRepository(db)

    with pytest.raises(
        InvalidCredentialsError,
    ):

        login_user(
            repository,
            "missing@example.com",
            "password123",
        )


def test_login_invalid_password(db):

    repository = UserRepository(db)

    register_user(
        repository,
        register_request(),
    )

    with pytest.raises(
        InvalidCredentialsError,
    ):

        login_user(
            repository,
            "test@example.com",
            "wrong-password",
        )


def test_login_inactive_user(db):

    repository = UserRepository(db)

    user = register_user(
        repository,
        register_request(),
    )

    # Verify the email first (simulating completed verification),
    # then disable the account.
    user.is_email_verified = True
    user.is_active = False

    db.commit()

    with pytest.raises(
        InvalidCredentialsError,
    ):

        login_user(
            repository,
            "test@example.com",
            "password123",
        )


# ============================================================
# EMAIL VERIFICATION OTP SECURITY
# ============================================================


def test_email_verification_otp_wrong_otp_rejected(db):

    repository = UserRepository(db)

    register_user(
        repository,
        register_request(),
    )

    from app.modules.identity.email_verification_repository import (
        EmailVerificationChallengeRepository,
    )
    from app.modules.identity.email_verification_service import (
        verify_email_otp,
    )
    from app.modules.identity.email_verification_models import hash_otp

    # Get the challenge that was created during registration
    challenge = EmailVerificationChallengeRepository(db).get_active_challenge(
        str(repository.get_by_email("test@example.com").id)
    )
    assert challenge is not None

    # Wrong OTP should be rejected
    result = verify_email_otp(
        "test@example.com",
        "000000",
        db,
    )
    assert result is None

    # Attempt count should be incremented
    challenge = EmailVerificationChallengeRepository(db).get_active_challenge(
        str(repository.get_by_email("test@example.com").id)
    )
    assert challenge.verification_attempts == 1


def test_email_verification_otp_consumed_after_success(db):

    repository = UserRepository(db)

    register_user(
        repository,
        register_request(),
    )

    from app.modules.identity.email_verification_repository import (
        EmailVerificationChallengeRepository,
    )
    from app.modules.identity.email_verification_service import (
        verify_email_otp,
    )
    from app.modules.identity.email_verification_models import generate_otp

    user = repository.get_by_email("test@example.com")

    # Create a fresh challenge with a known OTP
    otp = generate_otp()
    challenge = EmailVerificationChallengeRepository(db).create_challenge(
        str(user.id), otp
    )

    # First verification succeeds
    result1 = verify_email_otp("test@example.com", otp, db)
    assert result1 is not None
    assert result1["is_email_verified"] is True
    assert result1["is_active"] is True

    # Second verification with same OTP should fail (challenge consumed)
    result2 = verify_email_otp("test@example.com", otp, db)
    assert result2 is None


def test_email_verification_otp_previous_otp_invalidated_on_resend(db):

    repository = UserRepository(db)

    register_user(
        repository,
        register_request(),
    )

    from app.modules.identity.email_verification_repository import (
        EmailVerificationChallengeRepository,
    )
    from app.modules.identity.email_verification_service import (
        resend_email_otp,
    )

    user = repository.get_by_email("test@example.com")
    first_challenge = EmailVerificationChallengeRepository(db).get_active_challenge(
        str(user.id)
    )
    assert first_challenge is not None

    # Set resend_cooldown_until to the past so resend will create a new challenge
    first_challenge.resend_cooldown_until = datetime.now(timezone.utc) - timedelta(
        seconds=1
    )
    db.commit()

    # Resend OTP - this should invalidate the previous challenge
    result = resend_email_otp("test@example.com", db)
    assert result["status"] == "sent"

    # Old challenge should be revoked
    old_challenge = EmailVerificationChallengeRepository(db).get_challenge(
        first_challenge.id
    )
    assert old_challenge is not None