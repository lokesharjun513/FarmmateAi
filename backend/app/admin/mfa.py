"""TOTP multi-factor authentication primitives for administrators.

Design notes
------------
* RFC 6238 TOTP (SHA-1, 6 digits, 30 s step) implemented with the
  standard library so no new runtime dependency is required.
* The shared secret is encrypted at rest with AES-256-GCM. The key is
  derived from ``ADMIN_SESSION_SECRET`` (HKDF-SHA256), so a database
  dump alone does not expose usable TOTP secrets.
* A code is accepted only once: the step it belongs to is persisted on
  the administrator row and any step at or below it is rejected
  (replay protection, including within the +/-1 clock-skew window).
* Recovery codes are stored as keyed HMAC-SHA256 hashes and consumed
  atomically (single use).
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import secrets
import struct
import time
import uuid
from datetime import datetime, timezone

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

TOTP_DIGITS = 6
TOTP_STEP_SECONDS = 30
TOTP_WINDOW = 1  # accept one step of clock skew in each direction

RECOVERY_CODE_COUNT = 10

_SECRET_BYTES = 20  # 160 bits, the RFC 4226 recommendation
_ENC_SALT = b"farmmate-admin-mfa"
_ENC_INFO = b"totp-secret-encryption"


# ============================================================
# ENCRYPTION AT REST
# ============================================================


def _derive_encryption_key(admin_secret: str) -> bytes:
    return HKDF(
        algorithm=hashes.SHA256(),
        length=32,
        salt=_ENC_SALT,
        info=_ENC_INFO,
    ).derive(admin_secret.encode("utf-8"))


def encrypt_secret(secret: str, admin_secret: str) -> str:
    """Encrypt a TOTP secret for storage (AES-256-GCM, random nonce)."""
    key = _derive_encryption_key(admin_secret)
    nonce = secrets.token_bytes(12)
    ciphertext = AESGCM(key).encrypt(nonce, secret.encode("ascii"), None)
    return base64.b64encode(nonce + ciphertext).decode("ascii")


def decrypt_secret(blob: str, admin_secret: str) -> str:
    """Decrypt a stored TOTP secret. Raises ValueError when tampered."""
    try:
        raw = base64.b64decode(blob.encode("ascii"), validate=True)
    except Exception as exc:  # noqa: BLE001
        raise ValueError("Invalid TOTP secret encoding.") from exc
    if len(raw) < 13:
        raise ValueError("Invalid TOTP secret payload.")
    nonce, ciphertext = raw[:12], raw[12:]
    key = _derive_encryption_key(admin_secret)
    try:
        plaintext = AESGCM(key).decrypt(nonce, ciphertext, None)
    except Exception as exc:  # noqa: BLE001
        raise ValueError("TOTP secret could not be decrypted.") from exc
    return plaintext.decode("ascii")


# ============================================================
# SECRET / CODE GENERATION
# ============================================================


def generate_totp_secret() -> str:
    """Return a fresh base32 (unpadded) TOTP secret."""
    return (
        base64.b32encode(secrets.token_bytes(_SECRET_BYTES))
        .decode("ascii")
        .rstrip("=")
    )


def _decode_secret(secret: str) -> bytes:
    normalized = secret.strip().upper().replace(" ", "")
    padding = "=" * (-len(normalized) % 8)
    try:
        return base64.b32decode(normalized + padding, casefold=True)
    except Exception as exc:  # noqa: BLE001
        raise ValueError("Invalid TOTP secret.") from exc


def _hotp(key: bytes, counter: int) -> str:
    digest = hmac.new(key, struct.pack(">Q", counter), hashlib.sha1).digest()
    offset = digest[-1] & 0x0F
    binary = struct.unpack(">I", digest[offset : offset + 4])[0] & 0x7FFFFFFF
    return f"{binary % (10 ** TOTP_DIGITS):0{TOTP_DIGITS}d}"


def totp_code(secret: str, *, at_time: float | None = None) -> str:
    """Compute the current TOTP code (used by tests and diagnostics)."""
    timestamp = time.time() if at_time is None else at_time
    return _hotp(_decode_secret(secret), int(timestamp) // TOTP_STEP_SECONDS)


def current_step(at_time: float | None = None) -> int:
    timestamp = time.time() if at_time is None else at_time
    return int(timestamp) // TOTP_STEP_SECONDS


def verify_totp(
    secret: str,
    code: str,
    *,
    last_used_step: int | None,
    at_time: float | None = None,
) -> int | None:
    """Validate a TOTP code.

    Returns the matched time step (to persist as replay protection) or
    ``None`` when the code is invalid, replayed, or malformed.
    """
    code = (code or "").strip().replace(" ", "")
    if len(code) != TOTP_DIGITS or not code.isdigit():
        return None

    key = _decode_secret(secret)
    step = current_step(at_time)

    for offset in range(-TOTP_WINDOW, TOTP_WINDOW + 1):
        candidate = step + offset
        if candidate < 0:
            continue
        if last_used_step is not None and candidate <= last_used_step:
            # Already used (or older than a used code): reject replay.
            continue
        if hmac.compare_digest(_hotp(key, candidate), code):
            return candidate
    return None


def provisioning_uri(secret: str, *, account: str, issuer: str) -> str:
    """otpauth:// URI for authenticator apps."""
    from urllib.parse import quote, urlencode

    label = quote(f"{issuer}:{account}", safe="")
    params = urlencode(
        {
            "secret": secret,
            "issuer": issuer,
            "algorithm": "SHA1",
            "digits": TOTP_DIGITS,
            "period": TOTP_STEP_SECONDS,
        }
    )
    return f"otpauth://totp/{label}?{params}"


# ============================================================
# RECOVERY CODES
# ============================================================


def normalize_recovery_code(code: str) -> str:
    return "".join(ch for ch in (code or "").lower() if ch.isalnum())


def generate_recovery_codes(count: int = RECOVERY_CODE_COUNT) -> list[str]:
    codes = []
    for _ in range(count):
        raw = secrets.token_hex(5)  # 40 bits
        codes.append(f"{raw[:5]}-{raw[5:]}")
    return codes


def hash_recovery_code(code: str, admin_secret: str) -> str:
    normalized = normalize_recovery_code(code)
    return hmac.new(
        admin_secret.encode("utf-8"),
        b"recovery:" + normalized.encode("ascii"),
        hashlib.sha256,
    ).hexdigest()


# ============================================================
# PENDING-MFA HANDOFF TOKEN
# ============================================================

MFA_PENDING_COOKIE_NAME = "farmmate_admin_mfa_pending"
MFA_PENDING_TTL_SECONDS = 300


def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).decode("ascii").rstrip("=")


def _b64url_decode(value: str) -> bytes:
    padding = "=" * (-len(value) % 4)
    return base64.urlsafe_b64decode(value + padding)


def create_mfa_pending_token(
    admin_id: uuid.UUID,
    admin_secret: str,
    *,
    now: datetime | None = None,
) -> str:
    issued = int((now or datetime.now(timezone.utc)).timestamp())
    expires = issued + MFA_PENDING_TTL_SECONDS
    payload = f"{admin_id}:{expires}"
    signature = hmac.new(
        admin_secret.encode("utf-8"),
        b"mfa-pending:" + payload.encode("ascii"),
        hashlib.sha256,
    ).digest()
    return f"{_b64url(payload.encode('ascii'))}.{_b64url(signature)}"


def verify_mfa_pending_token(
    token: str | None,
    admin_secret: str,
    *,
    now: datetime | None = None,
) -> uuid.UUID | None:
    if not token or "." not in token:
        return None
    payload_part, signature_part = token.split(".", 1)
    try:
        payload = _b64url_decode(payload_part).decode("ascii")
        signature = _b64url_decode(signature_part)
        admin_id_text, expires_text = payload.rsplit(":", 1)
        admin_id = uuid.UUID(admin_id_text)
        expires = int(expires_text)
    except (ValueError, TypeError):
        return None

    expected = hmac.new(
        admin_secret.encode("utf-8"),
        b"mfa-pending:" + payload.encode("ascii"),
        hashlib.sha256,
    ).digest()
    if not hmac.compare_digest(signature, expected):
        return None

    current = (now or datetime.now(timezone.utc)).timestamp()
    if expires < current:
        return None
    return admin_id
