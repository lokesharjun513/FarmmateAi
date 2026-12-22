import bcrypt


# bcrypt only considers the first 72 bytes of a password. Longer inputs
# are rejected explicitly instead of being silently truncated (bcrypt 5
# raises ValueError) or producing misleading authentication failures.
MAX_PASSWORD_BYTES = 72


def password_size_error(password: str) -> str | None:
    """Return an error message when the password exceeds bcrypt's limit."""
    if password is None:
        return "Password cannot be empty."
    if len(password.encode("utf-8")) > MAX_PASSWORD_BYTES:
        return (
            "Password must be at most "
            f"{MAX_PASSWORD_BYTES} bytes when UTF-8 encoded."
        )
    return None


# ============================================================
# PASSWORD HASHING
# ============================================================


def hash_password(password: str) -> str:
    """
    Hash a plain-text password using bcrypt.

    The plain-text password is never stored.
    """

    if not password:
        raise ValueError("Password cannot be empty.")

    size_error = password_size_error(password)
    if size_error:
        raise ValueError(size_error)

    password_bytes = password.encode("utf-8")

    hashed_password = bcrypt.hashpw(
        password_bytes,
        bcrypt.gensalt(),
    )

    return hashed_password.decode("utf-8")


# ============================================================
# PASSWORD VERIFICATION
# ============================================================


def verify_password(
    password: str,
    hashed_password: str,
) -> bool:
    """
    Verify a plain-text password against a bcrypt hash.

    Returns False for invalid or corrupted stored hashes
    instead of allowing the authentication request to fail.
    """

    if not password or not hashed_password:
        return False

    try:

        return bcrypt.checkpw(
            password.encode("utf-8"),
            hashed_password.encode("utf-8"),
        )

    except (ValueError, TypeError):
        return False