import os
from typing import Literal
from urllib.parse import urlparse

from dotenv import load_dotenv
from pydantic import Field, SecretStr
from pydantic import field_validator, model_validator, ValidationInfo
from pydantic_settings import BaseSettings, SettingsConfigDict


# ============================================================
# ENVIRONMENT FILE PRELOAD
#
# Real environment variables always win over dotenv files
# (load_dotenv never overrides an existing os.environ entry).
#
# For APP_ENV=test, `.env.test` is loaded first so its values
# take precedence over the shared `.env`; the shared `.env`
# then fills in anything the test file does not set.
# ============================================================

_app_env = os.environ.get("APP_ENV", "development")

if _app_env == "test":
    load_dotenv(".env.test")
load_dotenv(".env")


class Settings(BaseSettings):
    # ==========================
    # Application
    # ==========================

    APP_NAME: str = "FarmMate AI"
    APP_VERSION: str = "1.0.0"

    APP_ENV: Literal[
        "development",
        "testing",
        "staging",
        "test",
        "production",
    ] = "development"

    # Comma-separated list of allowed browser origins.
    # Localhost origins are always allowed outside of production.
    ALLOWED_ORIGINS: str = ""

    # ==========================
    # Database
    # ==========================

    DATABASE_URL: str

    @field_validator("DATABASE_URL")
    @classmethod
    def _reject_production_db_in_test(
        cls,
        value: str,
        info: ValidationInfo,
    ) -> str:
        env = info.data.get("APP_ENV", "development")
        if env not in ("test", "testing"):
            return value

        lowered = value.lower().strip()

        # Always reject the known production Supabase endpoint.
        if "pooler.supabase.com" in lowered:
            raise ValueError(
                "DATABASE_URL points at the production Supabase host; "
                "refusing to connect from APP_ENV={}.".format(env)
            )

        # Fail-closed: reject any remote host in test/testing mode.
        # Parsing (not prefix-matching) is essential — the URL may carry
        # credentials before the host, e.g.
        #   postgresql+psycopg://user:pass@localhost:5432/db
        # Allowed (no network, or loopback only):
        #   sqlite:///:memory:   sqlite:///path
        #   postgresql://localhost[:port]/db   (+127.0.0.1, +driver prefix)
        #   unix:/path/to/socket
        # Everything else (Supabase regional hosts, AWS, Neon, Railway,
        # Render, ...) is rejected.
        try:
            hostname = (urlparse(value).hostname or "").lower()
        except ValueError:
            hostname = ""

        is_loopback = hostname in ("localhost", "127.0.0.1", "::1") or hostname.startswith("127.")
        is_sqlite = lowered.startswith("sqlite")
        is_unix_socket = lowered.startswith("unix:")

        if not is_loopback and not is_sqlite and not is_unix_socket and hostname:
            raise ValueError(
                "APP_ENV={} refuses to connect to a remote database. "
                "Use a local/isolated database or sqlite:///:memory:. "
                "Current DATABASE_URL: {}"
                .format(env, value[: max(len(value) - 10, 0)] + "...")
            )

        return value

    @model_validator(mode="after")
    def _enforce_email_isolation_and_production_validation(self):
        # Hard guard: test environments can never send real external
        # email, even if EMAIL_PROVIDER=brevo is accidentally configured.
        if self.APP_ENV in ("test", "testing"):
            self.EMAIL_PROVIDER = "disabled"

        # Production startup validation: fail fast if the configured
        # provider is missing its required settings.
        if self.APP_ENV == "production":
            if self.EMAIL_PROVIDER == "brevo":
                if not self.BREVO_API_KEY or not self.BREVO_API_KEY.get_secret_value():
                    raise ValueError(
                        "EMAIL_PROVIDER=brevo requires BREVO_API_KEY in production."
                    )
                if not self.EMAIL_FROM:
                    raise ValueError(
                        "EMAIL_PROVIDER=brevo requires EMAIL_FROM in production."
                    )
            elif self.EMAIL_PROVIDER == "smtp":
                if not all([self.SMTP_HOST, self.SMTP_PORT, self.SMTP_USER, self.SMTP_PASS, self.SMTP_FROM]):
                    raise ValueError(
                        "EMAIL_PROVIDER=smtp requires the SMTP_* settings in production."
                    )
        return self

    # ==========================
    # JWT
    # ==========================

    JWT_SECRET_KEY: str
    JWT_ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 30

    # ==========================
    # AI
    # ==========================

    AI_API_URL: str = Field(min_length=1)
    AI_API_KEY: SecretStr = Field(min_length=1)
    AI_MODEL: str = Field(min_length=1)

    AI_TEMPERATURE: float = 0.2
    AI_MAX_TOKENS: int = 4096
    AI_REQUEST_TIMEOUT: float = 60.0

    CROP_PLAN_MAX_TOKENS: int = 6000

    # ==========================
    # Weather (WeatherAPI.com)
    # ==========================

    # API key for https://www.weatherapi.com/ (forecast API).
    # Read from the WEATHERAPI_API_KEY environment variable only.
    WEATHERAPI_API_KEY: SecretStr | None = None

    # ==========================
    # Firebase Admin
    # ==========================

    FIREBASE_SERVICE_ACCOUNT_KEY_PATH: str | None = None

    # ==========================
    # Storage
    # ==========================

    UPLOAD_DIR: str = "uploads"

    # ==========================
    # Logging
    # ==========================

    LOG_DIR: str = "logs"
    LOG_LEVEL: str = "INFO"

    # ==========================
    # SMTP
    # ==========================

    # Set to false in local test environments to guarantee that no
    # real email is ever sent from test runs.
    SMTP_ENABLED: bool = True

    SMTP_HOST: str | None = None
    SMTP_PORT: int | None = None
    SMTP_USER: str | None = None
    SMTP_PASS: str | None = None
    SMTP_FROM: str | None = None

    # ==========================
    # Email
    # ==========================

    EMAIL_PROVIDER: Literal["brevo", "smtp", "disabled"] = "brevo"
    BREVO_API_KEY: SecretStr | None = None
    EMAIL_FROM: str | None = None
    EMAIL_FROM_NAME: str = "FarmMate AI"
    EMAIL_TIMEOUT_SECONDS: float = 10.0

    # Minutes a password-reset OTP stays valid; shared by the
    # challenge repository and the OTP email template.
    OTP_EXPIRE_MINUTES: int = 5

    # ==========================
    # Environment configuration
    # ==========================

    # Dotenv files are preloaded above (app-env aware); real
    # environment variables set by the shell/scripts/Render are
    # read here with the highest priority.
    model_config = SettingsConfigDict(
        env_file_encoding="utf-8",
        extra="ignore",
    )

    @property
    def is_development(self) -> bool:
        return self.APP_ENV == "development"

    @property
    def is_local_test(self) -> bool:
        # Local interactive testing environment (Flutter Web + local
        # FastAPI + separate test database). Distinct from "testing",
        # which is used by the automated pytest suite.
        return self.APP_ENV == "test"

    @property
    def is_production(self) -> bool:
        return self.APP_ENV == "production"


settings = Settings()
