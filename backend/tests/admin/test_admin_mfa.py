"""Administrator TOTP MFA: primitives, enrollment and login challenge."""

from __future__ import annotations

import re
from datetime import datetime, timedelta, timezone

import pytest

from app.admin import mfa
from app.admin.security import password_policy_errors
from tests.admin.conftest import ADMIN_PASSWORD, extract_csrf


# ============================================================
# TOTP PRIMITIVES (RFC 6238 test vectors)
# ============================================================


RFC_SECRET_ASCII = b"12345678901234567890"
RFC_SECRET_B32 = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"


@pytest.mark.parametrize(
    ("timestamp", "expected"),
    [
        # RFC 6238 SHA-1 vectors truncated to 6 digits.
        (59, "287082"),
        (1111111109, "081804"),
        (1234567890, "005924"),
        (2000000000, "279037"),
    ],
)
def test_totp_matches_rfc6238_vectors(timestamp, expected):
    assert mfa.totp_code(RFC_SECRET_B32, at_time=timestamp) == expected


def test_verify_totp_accepts_current_code():
    code = mfa.totp_code(RFC_SECRET_B32, at_time=1_000_000)
    step = mfa.verify_totp(
        RFC_SECRET_B32,
        code,
        last_used_step=None,
        at_time=1_000_000,
    )
    assert step == 1_000_000 // 30


def test_verify_totp_rejects_replay():
    code = mfa.totp_code(RFC_SECRET_B32, at_time=1_000_000)
    step = mfa.verify_totp(
        RFC_SECRET_B32, code, last_used_step=None, at_time=1_000_000
    )
    assert step is not None
    assert (
        mfa.verify_totp(
            RFC_SECRET_B32,
            code,
            last_used_step=step,
            at_time=1_000_000,
        )
        is None
    )


def test_verify_totp_rejects_malformed():
    for value in ("", "abcdef", "12345", "1234567"):
        assert (
            mfa.verify_totp(
                RFC_SECRET_B32,
                value,
                last_used_step=None,
                at_time=1_000_000,
            )
            is None
        )


def test_secret_encryption_roundtrip_and_tamper_detection():
    secret = mfa.generate_totp_secret()
    blob = mfa.encrypt_secret(secret, "admin-secret-" * 3)

    assert secret not in blob
    assert (
        mfa.decrypt_secret(blob, "admin-secret-" * 3) == secret
    )

    with pytest.raises(ValueError):
        mfa.decrypt_secret(blob, "different-secret-" * 3)


def test_pending_token_roundtrip_and_expiry():
    from uuid import uuid4

    admin_id = uuid4()
    secret = "admin-secret-" * 3
    now = datetime(2026, 1, 1, tzinfo=timezone.utc)

    token = mfa.create_mfa_pending_token(admin_id, secret, now=now)
    assert mfa.verify_mfa_pending_token(token, secret, now=now) == admin_id

    later = now + timedelta(
        seconds=mfa.MFA_PENDING_TTL_SECONDS + 1
    )
    assert mfa.verify_mfa_pending_token(token, secret, now=later) is None
    assert mfa.verify_mfa_pending_token(token, "other" * 10, now=now) is None
    assert mfa.verify_mfa_pending_token("garbage", secret, now=now) is None


def test_recovery_code_hashing_normalizes_input():
    secret = "admin-secret-" * 3
    code = "abcde-12345"
    assert mfa.hash_recovery_code(
        code, secret
    ) == mfa.hash_recovery_code("ABCDE 12345", secret)


def test_admin_password_policy_rejects_over_72_bytes():
    password = "Aa1!" + "x" * 80
    assert password_policy_errors(password)


# ============================================================
# ENROLLMENT AND LOGIN CHALLENGE
# ============================================================


def _secret_from_page(html: str) -> str:
    match = re.search(r'value="([A-Z2-7]+)" readonly', html)
    assert match, "setup secret not found"
    return match.group(1)


def _recovery_codes_from_page(html: str) -> list[str]:
    return re.findall(r"<li><code>([0-9a-f\-]+)</code></li>", html)


def _enroll(client, login, super_admin):
    login(super_admin.email)
    page = client.get("/admin/security")
    assert page.status_code == 200

    secret = _secret_from_page(page.text)
    csrf = extract_csrf(page.text)
    code = mfa.totp_code(secret)

    confirmed = client.post(
        "/admin/security/mfa/confirm",
        data={"csrf_token": csrf, "code": code},
    )
    assert confirmed.status_code == 200, confirmed.text
    codes = _recovery_codes_from_page(confirmed.text)
    assert len(codes) == mfa.RECOVERY_CODE_COUNT
    return secret, codes


def test_enrollment_and_mfa_login(client, login, super_admin):
    secret, _codes = _enroll(client, login, super_admin)

    logout_csrf = extract_csrf(client.get("/admin").text)
    client.post(
        "/admin/logout", data={"csrf_token": logout_csrf}
    )

    page = login(super_admin.email)
    assert page.status_code == 200
    assert "/admin/login/mfa" in page.text
    csrf = extract_csrf(page.text)

    verified = client.post(
        "/admin/login/mfa",
        data={
            "csrf_token": csrf,
            "code": mfa.totp_code(secret),
            "next": "/admin",
        },
        follow_redirects=False,
    )
    assert verified.status_code == 303
    assert client.get("/admin").status_code == 200


def test_mfa_code_cannot_be_replayed(client, login, super_admin):
    secret, _codes = _enroll(client, login, super_admin)

    logout_csrf = extract_csrf(client.get("/admin").text)
    client.post("/admin/logout", data={"csrf_token": logout_csrf})

    page = login(super_admin.email)
    csrf = extract_csrf(page.text)
    code = mfa.totp_code(secret)

    first = client.post(
        "/admin/login/mfa",
        data={"csrf_token": csrf, "code": code, "next": "/admin"},
        follow_redirects=False,
    )
    assert first.status_code == 303

    logout_csrf = extract_csrf(client.get("/admin").text)
    client.post("/admin/logout", data={"csrf_token": logout_csrf})

    page = login(super_admin.email)
    csrf = extract_csrf(page.text)
    replayed = client.post(
        "/admin/login/mfa",
        data={"csrf_token": csrf, "code": code, "next": "/admin"},
        follow_redirects=False,
    )
    assert replayed.status_code == 401


def test_recovery_code_is_single_use(client, login, super_admin):
    _secret, codes = _enroll(client, login, super_admin)

    logout_csrf = extract_csrf(client.get("/admin").text)
    client.post("/admin/logout", data={"csrf_token": logout_csrf})

    page = login(super_admin.email)
    csrf = extract_csrf(page.text)
    used = client.post(
        "/admin/login/mfa",
        data={"csrf_token": csrf, "code": codes[0], "next": "/admin"},
        follow_redirects=False,
    )
    assert used.status_code == 303

    logout_csrf = extract_csrf(client.get("/admin").text)
    client.post("/admin/logout", data={"csrf_token": logout_csrf})

    page = login(super_admin.email)
    csrf = extract_csrf(page.text)
    reused = client.post(
        "/admin/login/mfa",
        data={"csrf_token": csrf, "code": codes[0], "next": "/admin"},
        follow_redirects=False,
    )
    assert reused.status_code == 401


def test_mfa_challenge_is_rate_limited(client, login, super_admin):
    from app.core.config import settings

    _secret, _codes = _enroll(client, login, super_admin)

    logout_csrf = extract_csrf(client.get("/admin").text)
    client.post("/admin/logout", data={"csrf_token": logout_csrf})

    page = login(super_admin.email)
    csrf = extract_csrf(page.text)

    statuses = []
    for _ in range(settings.ADMIN_LOGIN_MAX_ATTEMPTS + 1):
        response = client.post(
            "/admin/login/mfa",
            data={"csrf_token": csrf, "code": "000000", "next": "/admin"},
            follow_redirects=False,
        )
        statuses.append(response.status_code)
        csrf = extract_csrf(response.text)

    assert statuses[-1] == 429


def test_disable_requires_password_and_code(client, login, super_admin):
    secret, _codes = _enroll(client, login, super_admin)

    page = client.get("/admin/security")
    csrf = extract_csrf(page.text)

    wrong_password = client.post(
        "/admin/security/mfa/disable",
        data={
            "csrf_token": csrf,
            "password": "not-the-password",
            "code": mfa.totp_code(secret),
        },
    )
    assert wrong_password.status_code == 400
    assert "Password is incorrect" in wrong_password.text

    disabled = client.post(
        "/admin/security/mfa/disable",
        data={
            "csrf_token": csrf,
            "password": ADMIN_PASSWORD,
            "code": mfa.totp_code(secret),
        },
    )
    assert disabled.status_code == 200
    assert "disabled" in disabled.text.lower()


# ============================================================
# EXPIRY, BYPASS AND AT-REST STORAGE
# ============================================================


def test_verify_totp_rejects_expired_code():
    """A code outside the +/-1 step skew window is expired."""
    now = 1_000_000
    expired = mfa.totp_code(
        RFC_SECRET_B32, at_time=now - 5 * mfa.TOTP_STEP_SECONDS
    )
    assert (
        mfa.verify_totp(
            RFC_SECRET_B32,
            expired,
            last_used_step=None,
            at_time=now,
        )
        is None
    )


def test_password_login_does_not_establish_session_before_mfa(
    client, login, super_admin
):
    """The password step alone must never grant an admin session."""
    _secret, _codes = _enroll(client, login, super_admin)

    logout_csrf = extract_csrf(client.get("/admin").text)
    client.post("/admin/logout", data={"csrf_token": logout_csrf})

    page = login(super_admin.email)
    assert page.status_code == 200
    assert "/admin/login/mfa" in page.text

    blocked = client.get("/admin", follow_redirects=False)
    assert blocked.status_code in (302, 303, 307)
    assert "/admin/login" in blocked.headers.get("location", "")


def test_recovery_codes_are_stored_hashed(
    client, login, super_admin, db
):
    """Recovery codes are keyed hashes at rest, never plaintext."""
    from app.admin.models import AdminRecoveryCode
    from app.core.config import settings

    _secret, codes = _enroll(client, login, super_admin)
    db.expire_all()
    rows = db.query(AdminRecoveryCode).all()
    assert len(rows) == len(codes)

    admin_secret = settings.ADMIN_SESSION_SECRET.get_secret_value()
    stored = {row.code_hash for row in rows}
    expected = {
        mfa.hash_recovery_code(code, admin_secret) for code in codes
    }
    assert stored == expected
    for code in codes:
        assert code not in stored
        assert code.replace("-", "") not in stored
    assert all(row.used_at is None for row in rows)
