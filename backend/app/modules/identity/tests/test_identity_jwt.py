from datetime import UTC, datetime, timedelta
from uuid import uuid4

import pytest
import jwt

from app.core.config import settings
from app.modules.identity.jwt import (
    create_token_payload,
    create_access_token,
    decode_access_token,
)


# ============================================================
# PAYLOAD
# ============================================================


def test_create_token_payload():

    user_id = str(uuid4())

    payload = create_token_payload(
        user_id,
    )

    assert payload["sub"] == user_id
    assert payload["type"] == "access"
    assert "iat" in payload
    assert "exp" in payload
    assert "jti" in payload


def test_token_has_expiration():

    user_id = str(uuid4())

    payload = create_token_payload(
        user_id,
    )

    assert payload["exp"] > payload["iat"]


# ============================================================
# CREATE TOKEN
# ============================================================


def test_create_access_token():

    user_id = str(uuid4())

    token = create_access_token(
        user_id,
    )

    assert isinstance(token, str)
    assert token.count(".") == 2


# ============================================================
# DECODE TOKEN
# ============================================================


def test_decode_access_token():

    user_id = str(uuid4())

    token = create_access_token(
        user_id,
    )

    payload = decode_access_token(
        token,
    )

    assert payload["sub"] == user_id
    assert payload["type"] == "access"


def test_decode_invalid_token():

    with pytest.raises(ValueError):

        decode_access_token(
            "invalid.token.value",
        )


def test_decode_expired_token():

    now = datetime.now(UTC)

    payload = {
        "sub": str(uuid4()),
        "iat": now - timedelta(minutes=10),
        "exp": now - timedelta(minutes=5),
        "jti": str(uuid4()),
        "type": "access",
    }

    token = jwt.encode(
        payload,
        settings.JWT_SECRET_KEY,
        algorithm=settings.JWT_ALGORITHM,
    )

    with pytest.raises(ValueError):

        decode_access_token(
            token,
        )


def test_decode_token_without_subject():

    now = datetime.now(UTC)

    payload = {
        "iat": now,
        "exp": now + timedelta(minutes=10),
        "jti": str(uuid4()),
        "type": "access",
    }

    token = jwt.encode(
        payload,
        settings.JWT_SECRET_KEY,
        algorithm=settings.JWT_ALGORITHM,
    )

    with pytest.raises(ValueError):

        decode_access_token(
            token,
        )


# ============================================================
# COMPATIBILITY AND ALGORITHM HARDENING
# ============================================================

COMPAT_SECRET = "legacy-jose-compat-secret-0123456789abcdef"

# Minted with python-jose 3.5.0 (HS256) before the PyJWT migration.
LEGACY_JOSE_TOKEN = (
    "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9."
    "eyJzdWIiOiIxMTExMTExMS0xMTExLTExMTEtMTExMS0xMTExMTExMTExMTEiLCJpYXQiOjE3MDAwMDAwMDAsImlhdF90cyI6MTcwMDAwMDAwMC4yNSwiZXhwIjo0MTAyNDQ0ODAwLCJqdGkiOiIyMjIyMjIyMi0yMjIyLTIyMjItMjIyMi0yMjIyMjIyMjIyMjIiLCJ0eXBlIjoiYWNjZXNzIn0."
    "G3wcxnYLVfwOkys165oORw3LqbbiiSV-wDnenbovwTE"
)


def _pin_settings(monkeypatch, *, secret=COMPAT_SECRET, algorithm="HS256"):
    monkeypatch.setattr(settings, "JWT_SECRET_KEY", secret)
    monkeypatch.setattr(settings, "JWT_ALGORITHM", algorithm)


def test_token_without_expiration_is_rejected():
    payload = _valid_payload()
    del payload["exp"]
    token = create_access_token(payload["sub"], payload=payload)
    with pytest.raises(ValueError):
        decode_access_token(token)


def _valid_payload(**overrides):
    now = datetime.now(UTC)
    payload = {
        "sub": str(uuid4()),
        "type": "access",
        "iat": now,
        "iat_ts": now.timestamp(),
        "exp": now + timedelta(minutes=5),
        "jti": str(uuid4()),
    }
    payload.update(overrides)
    return payload


def test_legacy_python_jose_token_is_still_accepted(monkeypatch):
    """Tokens signed by the previous library remain valid (same key/alg)."""
    _pin_settings(monkeypatch)

    payload = decode_access_token(LEGACY_JOSE_TOKEN)

    assert payload["sub"] == "11111111-1111-1111-1111-111111111111"
    assert payload["type"] == "access"
    assert payload["iat"] == 1700000000
    assert payload["iat_ts"] == pytest.approx(1700000000.25)
    assert payload["exp"] == 4102444800


def test_legacy_token_is_rejected_under_a_different_secret(monkeypatch):
    _pin_settings(monkeypatch, secret="another-secret-0123456789abcdefghij")

    with pytest.raises(ValueError):
        decode_access_token(LEGACY_JOSE_TOKEN)


def test_newly_issued_token_roundtrips(monkeypatch):
    _pin_settings(monkeypatch)
    user_id = str(uuid4())

    payload = decode_access_token(create_access_token(user_id))

    assert payload["sub"] == user_id
    assert payload["type"] == "access"
    assert payload["exp"] > payload["iat"]


def test_token_signed_with_wrong_key_is_rejected(monkeypatch):
    _pin_settings(monkeypatch)
    token = jwt.encode(
        _valid_payload(),
        "attacker-controlled-secret-0123456789abcdef",
        algorithm="HS256",
    )

    with pytest.raises(ValueError):
        decode_access_token(token)


def test_tampered_signature_is_rejected(monkeypatch):
    _pin_settings(monkeypatch)
    token = create_access_token(str(uuid4()))
    replacement = "AAAA" if not token.endswith("AAAA") else "BBBB"
    tampered = token[:-4] + replacement

    with pytest.raises(ValueError):
        decode_access_token(tampered)


def test_algorithm_confusion_is_rejected(monkeypatch):
    """A token signed HS512 with the same secret is refused when HS256 is
    the only trusted algorithm."""
    _pin_settings(monkeypatch, algorithm="HS256")
    token = jwt.encode(_valid_payload(), COMPAT_SECRET, algorithm="HS512")

    with pytest.raises(ValueError):
        decode_access_token(token)


def test_unsigned_token_is_rejected(monkeypatch):
    _pin_settings(monkeypatch)
    token = jwt.encode(_valid_payload(), None, algorithm="none")

    with pytest.raises(ValueError):
        decode_access_token(token)


def test_malformed_tokens_are_rejected(monkeypatch):
    _pin_settings(monkeypatch)
    for bad in ("", "abc", "a.b", "a.b.c.d", "....", "not.a.jwt"):
        with pytest.raises(ValueError):
            decode_access_token(bad)


def test_invalid_subject_claim_type_is_rejected(monkeypatch):
    _pin_settings(monkeypatch)
    token = jwt.encode(_valid_payload(sub=12345), COMPAT_SECRET, algorithm="HS256")

    with pytest.raises(ValueError):
        decode_access_token(token)


def test_invalid_exp_claim_type_is_rejected(monkeypatch):
    _pin_settings(monkeypatch)
    token = jwt.encode(
        _valid_payload(exp="tomorrow"), COMPAT_SECRET, algorithm="HS256"
    )

    with pytest.raises(ValueError):
        decode_access_token(token)
