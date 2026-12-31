import os
import re
from dataclasses import dataclass
from ipaddress import ip_address
from urllib.parse import parse_qs, urlparse
from typing import Literal
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from dotenv import load_dotenv
from pydantic import Field, SecretStr
from pydantic import field_validator, model_validator, ValidationInfo
from pydantic_settings import BaseSettings, SettingsConfigDict


AI_GATEWAY_COMBO_NAME = "farmmate-auto"
_PROVIDER_ENV_RE = re.compile(r"^AI_PROVIDER_(\d+)_([A-Z0-9_]+)$")
_PROVIDER_NAME_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{0,47}$")
_PROVIDER_FIELDS = frozenset(
    {
        "NAME",
        # Spec-canonical name is URL; API_URL is accepted as an alias.
        "URL",
        "API_URL",
        "KEY",
        "API_KEY",
        "ENABLED",
        "APPROVED",
        "FREE_TIER_VERIFIED",
        "FREE_MODELS", "RPM", "TPM", "RPD", "MAX_CONCURRENT", "MODEL_CONCURRENT",
        "TOKEN_FIELD", "TEMPERATURE_ENABLED", "REASONING_EFFORT", "INPUT_ONLY",
        "DISCOVERY_ENABLED", "INFERENCE_SCOPE",
    }
)


@dataclass(frozen=True)
class AIProviderConfig:
    """Validated OpenAI-compatible provider destination.

    API keys are held in ``SecretStr`` and excluded from serialization.
    """

    number: int
    name: str
    api_url: str
    api_key: SecretStr | None
    enabled: bool = True
    approved: bool = False
    free_tier_verified: bool = False
    free_models: tuple[str,...] = ()
    rpm: int | None = None
    tpm: int | None = None
    rpd: int | None = None
    max_concurrent: int = 2
    model_concurrent: int = 1
    token_field: str | None = None
    temperature_enabled: bool = True
    reasoning_effort: str | None = None
    input_only: bool = False
    # Authorizes metadata-only GET /models discovery for this configured
    # provider. Never authorizes inference or farmer-data processing.
    discovery_enabled: bool = True
    # "production" providers may receive (sanitized) farmer traffic once all
    # approval gates pass; "synthetic_only" providers (e.g. a Gemini Free
    # Tier project, whose terms forbid personal/confidential data and use
    # content for product improvement) are hard-blocked from the production
    # generate() path at the execution boundary and may only be used by the
    # separately-authorized synthetic benchmark path.
    inference_scope: str = "production"

    def __repr__(self) -> str:
        return (
            f"AIProviderConfig(number={self.number!r}, name={self.name!r}, "
            f"enabled={self.enabled!r}, "
            f"approved={self.approved!r})"
        )


def _provider_bool(raw: str) -> bool:
    lowered = raw.strip().lower()
    if lowered in {"1", "true", "yes", "on"}:
        return True
    if lowered in {"0", "false", "no", "off"}:
        return False
    raise ValueError("must be a boolean (true/false)")


def _validate_provider_url(value: str, *, field_name: str) -> str:
    candidate = (value or "").strip()
    if not candidate:
        raise ValueError(f"AI provider {field_name} is missing.")
    parsed = urlparse(candidate)
    host = parsed.hostname or ""
    if (parsed.scheme != "https" or not host or parsed.port == 0
        or len(candidate)>2048 or re.search(r"[\s\\?#@%;]", candidate)
        or not re.fullmatch(r"(?:[a-z0-9-]+\.)+[a-z][a-z0-9-]*", host)
        or host.endswith((".localhost",".internal",".local"))
        or not re.fullmatch(r"[/a-zA-Z0-9._~-]*",parsed.path) or ".." in parsed.path):
        raise ValueError(f"{field_name} must be a full https:// base URL.")
    path=parsed.path.rstrip("/").removesuffix("/chat/completions").removesuffix("/models")
    return f"https://{host}" + (f":{parsed.port}" if parsed.port not in (443,None) else "") + path


def _detect_provider_name(api_url: str) -> str:
    """Provider name derived from a base URL host when NAME is omitted."""
    host = (urlparse(api_url or "").hostname or "").lower()
    if host == "generativelanguage.googleapis.com":
        return "gemini"
    if host in ("freeai.com", "www.freeai.com"):
        return "freeai"
    label = host.split(".", 1)[0]
    label = re.sub(r"[^a-z0-9_-]", "-", label).strip("-_")[:48]
    return label if label and _PROVIDER_NAME_RE.fullmatch(label) else ""


def _parse_numbered_providers(
    environ: dict[str, str],
) -> tuple[tuple[AIProviderConfig, ...], tuple[str, ...]]:
    """Parse AI_PROVIDER_<n>_* variables for any (including
    non-contiguous) provider numbers.

    Returns ``(providers, incomplete_warnings)``. An enabled provider
    missing its URL or key is excluded from the active set and named in
    the warnings (variable names only, never values) so the owner can
    supply the credential; production startup turns warnings into a
    hard failure. Malformed present values always fail validation.
    """
    grouped: dict[int, dict[str, str]] = {}
    for key, value in environ.items():
        match = _PROVIDER_ENV_RE.match(key)
        if not match:
            continue
        number = int(match.group(1))
        field = match.group(2)
        if not 1 <= number <= 2147483647 or str(number)!=match.group(1):
            raise ValueError("AI provider numbers must be positive integers.")
        if field not in _PROVIDER_FIELDS:
            raise ValueError(
                f"AI_PROVIDER_{number}_{field} is not a supported provider setting."
            )
        grouped.setdefault(number, {})[field] = value

    providers: list[AIProviderConfig] = []
    warnings: list[str] = []
    names: set[str] = set()
    for number in sorted(grouped):
        raw = grouped[number]
        prefix = f"AI_PROVIDER_{number}_"

        # URL is the spec-canonical field; API_URL is an accepted alias.
        # Both present with different values is a conflicting config.
        url_value = (raw.get("URL") or "").strip()
        api_url_value = (raw.get("API_URL") or "").strip()
        if url_value and api_url_value and url_value != api_url_value:
            raise ValueError(
                f"{prefix}URL and {prefix}API_URL conflict; set only one."
            )
        raw_url = url_value or api_url_value

        name = (raw.get("NAME") or "").strip().lower()
        if not name:
            # Pasting only a base URL + key is enough: detect the provider
            # name from the host (gemini/freeai are recognised hosts; other
            # providers use their first DNS label). An explicit NAME still
            # wins and is required to disambiguate same-host providers.
            name = _detect_provider_name(raw_url)
            if not name:
                raise ValueError(f"{prefix}NAME is required.")
        if not _PROVIDER_NAME_RE.fullmatch(name):
            raise ValueError(
                f"{prefix}NAME must use lowercase letters, digits, '-' or '_'."
            )
        if name in names:
            raise ValueError(f"{prefix}NAME duplicates another provider name.")
        names.add(name)

        enabled = _provider_bool(raw.get("ENABLED", "true"))
        approved = _provider_bool(raw.get("APPROVED", "false"))
        free_tier_verified = _provider_bool(
            raw.get("FREE_TIER_VERIFIED", "false")
        )
        # KEY is the spec-canonical field; API_KEY is an accepted alias.
        key_value = (raw.get("KEY") or "").strip()
        api_key_value = (raw.get("API_KEY") or "").strip()
        if key_value and api_key_value and key_value != api_key_value:
            raise ValueError(
                f"{prefix}KEY and {prefix}API_KEY conflict; set only one."
            )
        api_key_raw = key_value or api_key_value
        api_key = SecretStr(api_key_raw) if api_key_raw else None

        api_url = _validate_provider_url(raw_url, field_name=prefix+"URL") if raw_url else ""
        if api_url and any(p.api_url==api_url or (api_key and p.api_key==api_key) for p in providers):
            raise ValueError(f"{prefix}URL or KEY duplicates another provider.")
        if api_key_raw and not re.fullmatch(r"[!-~]+",api_key_raw):
            raise ValueError(prefix+"KEY is invalid")
        if enabled and (not raw_url or api_key is None):
            missing = []
            if not raw_url:
                missing.append(f"{prefix}URL")
            if api_key is None:
                missing.append(f"{prefix}KEY")
            warnings.extend(missing)
            continue

        def limit(key,default=None,maximum=10**9):
            if key not in raw:
                return default
            if not raw[key].isdecimal() or not 1<=int(raw[key])<=maximum:
                raise ValueError(prefix+key+" out of range")
            return int(raw[key])
        capacity=limit("MAX_CONCURRENT",2,100)
        if raw.get("TOKEN_FIELD") not in (None,"none","max_tokens","max_completion_tokens"):
            raise ValueError(prefix+"TOKEN_FIELD invalid")
        if raw.get("REASONING_EFFORT") not in (None,"none","minimal","low","medium","high"):
            raise ValueError(prefix+"REASONING_EFFORT invalid")
        input_only = _provider_bool(raw.get("INPUT_ONLY","false"))
        discovery_enabled = _provider_bool(raw.get("DISCOVERY_ENABLED","true"))
        inference_scope = (raw.get("INFERENCE_SCOPE") or "production").strip().lower()
        if inference_scope not in ("production", "synthetic_only"):
            raise ValueError(prefix+"INFERENCE_SCOPE must be production or synthetic_only")

        providers.append(
            AIProviderConfig(
                number=number,
                name=name,
                api_url=api_url,
                api_key=api_key,
                enabled=enabled,
                approved=approved,
                free_tier_verified=free_tier_verified,
                free_models=tuple(x.strip() for x in raw.get("FREE_MODELS","").split(",") if x.strip()),
                rpm=limit("RPM"), tpm=limit("TPM"), rpd=limit("RPD"),
                max_concurrent=capacity,model_concurrent=limit("MODEL_CONCURRENT",1,capacity),
                token_field=raw.get("TOKEN_FIELD"),temperature_enabled=_provider_bool(raw.get("TEMPERATURE_ENABLED","true")),
                reasoning_effort=raw.get("REASONING_EFFORT"),
                input_only=input_only,
                discovery_enabled=discovery_enabled,
                inference_scope=inference_scope,
            )
        )
    return tuple(providers), tuple(warnings)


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

# Keys present before any dotenv preload are platform-injected (e.g. Render
# secrets). They must always win over local .env file values, including on
# Admin Portal provider reload, so a stale local file can never override or
# resurrect credentials configured by the platform.
PLATFORM_ENV_KEYS = frozenset(os.environ)

_app_env = os.environ.get("APP_ENV", "development")

if _app_env == "test":
    load_dotenv(".env.test")
if _app_env not in ("testing","test"):
    load_dotenv(".env")


def _is_loopback_host(host: str) -> bool:
    if host == "localhost":
        return True
    try:
        return ip_address(host).is_loopback
    except ValueError:
        return False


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

    # Comma-separated list of accepted Host headers. When empty the
    # check is disabled (development default). Set this in production
    # deployments that sit behind a known hostname.
    TRUSTED_HOSTS: str = ""

    # Maximum accepted request body size in bytes.
    MAX_REQUEST_BODY_BYTES: int = Field(default=1_048_576, ge=1024)

    @field_validator("ALLOWED_ORIGINS")
    @classmethod
    def _validate_allowed_origins(cls, value: str) -> str:
        entries = [entry.strip() for entry in (value or "").split(",")]
        entries = [entry for entry in entries if entry]
        if "*" in entries:
            raise ValueError(
                "ALLOWED_ORIGINS cannot contain '*' because credentialed "
                "CORS requests are enabled."
            )
        return ",".join(entries)

    # ==========================
    # Administration portal
    # ==========================

    # The portal is opt-in. When disabled no admin routes are registered.
    ADMIN_ENABLED: bool = False

    # Mount point for the whole portal (login, pages, static assets).
    ADMIN_BASE_PATH: str = "/admin"

    # Dedicated secret for admin session-token hashing and CSRF
    # derivation. Must be at least 32 characters and must differ from
    # JWT_SECRET_KEY. Required whenever ADMIN_ENABLED is true.
    ADMIN_SESSION_SECRET: SecretStr | None = None

    # Absolute session lifetime and idle timeout (minutes).
    ADMIN_SESSION_TTL_MINUTES: int = Field(default=480, ge=5, le=7 * 24 * 60)
    ADMIN_SESSION_IDLE_MINUTES: int = Field(default=30, ge=1, le=24 * 60)

    # Timezone used for dashboard day boundaries and date displays.
    ADMIN_REPORTING_TIMEZONE: str = "Asia/Kolkata"

    # Login brute-force protection window.
    ADMIN_LOGIN_MAX_ATTEMPTS: int = Field(default=5, ge=1, le=100)
    ADMIN_LOGIN_WINDOW_SECONDS: int = Field(default=900, ge=60, le=86400)

    # Explicit cookie policy override. When unset the admin cookie is
    # Secure only in production (local development runs over HTTP).
    ADMIN_COOKIE_SECURE: bool | None = None

    # Render terminates TLS at its proxy. Forwarded headers are only
    # trusted when this is explicitly enabled by the deployment.
    ADMIN_TRUST_PROXY_HEADERS: bool = False

    # TOTP multi-factor authentication. Enrollment is always available to
    # administrators; making it mandatory is opt-in so existing accounts
    # are never locked out without an explicit deployment decision.
    ADMIN_MFA_REQUIRED: bool = False
    ADMIN_MFA_ISSUER: str = "FarmMate Administration"

    @field_validator("ADMIN_BASE_PATH")
    @classmethod
    def _validate_admin_base_path(cls, value: str) -> str:
        value = (value or "").strip()
        if not value.startswith("/"):
            raise ValueError("ADMIN_BASE_PATH must start with '/'.")
        value = value.rstrip("/")
        if value in ("", "/"):
            raise ValueError(
                "ADMIN_BASE_PATH must be a non-root path such as /admin."
            )
        if any(ch in value for ch in ("?", "#", " ", "\\")):
            raise ValueError("ADMIN_BASE_PATH contains invalid characters.")
        return value

    # ==========================
    # Database
    # ==========================

    DATABASE_URL: str

    # SQLAlchemy QueuePool settings (PostgreSQL/other server databases).
    # Defaults match SQLAlchemy's previous implicit pool behaviour.
    # Keep these sized at or below the database plan's connection limit
    # divided by the number of application workers.
    DB_POOL_SIZE: int = Field(default=5, ge=1, le=100)
    DB_MAX_OVERFLOW: int = Field(default=10, ge=0, le=200)
    DB_POOL_TIMEOUT: int = Field(default=30, ge=1, le=300)
    DB_POOL_RECYCLE: int = Field(default=-1, ge=-1, le=86400)
    DB_POOL_PRE_PING: bool = True

    @field_validator("DATABASE_URL")
    @classmethod
    def _reject_production_db_in_test(
        cls,
        value: str,
        info: ValidationInfo,
    ) -> str:
        env = info.data.get("APP_ENV", "development")
        if env in ("test", "testing", "production"):
            query = parse_qs(urlparse(value).query, keep_blank_values=True)
            if any(
                key.lower() in {"host", "hostaddr", "port", "service", "dbname"}
                for key in query
            ):
                raise ValueError("DATABASE_URL must not override the connection target.")
            if len(query.get("sslmode", [])) > 1:
                raise ValueError("DATABASE_URL must specify at most one sslmode.")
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

        is_loopback = _is_loopback_host(hostname)
        is_sqlite = lowered.startswith("sqlite")
        is_unix_socket = lowered.startswith("unix:")

        if not is_sqlite and not is_unix_socket and not is_loopback:
            raise ValueError(
                "APP_ENV={} refuses to connect to a remote database. "
                "Use a local/isolated database or sqlite:///:memory:. "
                "Configured host: {}"
                .format(env, hostname)
            )

        return value

    @model_validator(mode="after")
    def _enforce_email_isolation_and_production_validation(self):
        # Build provider configurations from numbered variables first so
        # legacy variables remain a strict fallback only when no numbered
        # provider is present.
        try:
            parsed_providers, provider_warnings = _parse_numbered_providers(
                dict(os.environ)
            )
        except ValueError as exc:
            raise ValueError(str(exc)) from exc
        self.ai_provider_warnings = provider_warnings
        if provider_warnings and self.APP_ENV == "production":
            # Fail fast in production, naming only variables (never values).
            raise ValueError("; ".join(provider_warnings))

        if parsed_providers or provider_warnings:
            if self.AI_MODEL not in (None, AI_GATEWAY_COMBO_NAME):
                raise ValueError("Numbered providers require AI_MODEL=farmmate-auto")
            self.AI_MODEL = AI_GATEWAY_COMBO_NAME
        else:
            legacy_url = (self.AI_API_URL or "").strip()
            legacy_key = (
                self.AI_API_KEY.get_secret_value().strip()
                if self.AI_API_KEY is not None
                else ""
            )
            legacy_model = (self.AI_MODEL or "").strip()
            missing_legacy = [
                name
                for name, value in (
                    ("AI_API_URL", legacy_url),
                    ("AI_API_KEY", legacy_key),
                    ("AI_MODEL", legacy_model),
                )
                if not value
            ]
            if missing_legacy:
                raise ValueError(
                    "AI configuration is incomplete: "
                    f"{', '.join(missing_legacy)}. Configure numbered "
                    "AI_PROVIDER_<n>_* variables or the complete legacy trio."
                )
            legacy_host = (urlparse(legacy_url).hostname or "").lower()
            legacy_name = "freeai" if legacy_host == "www.freeai.com" else "legacy"
            parsed_providers = (
                AIProviderConfig(
                    number=1,
                    name=legacy_name,
                    api_url=_validate_provider_url(
                        legacy_url,
                        field_name="AI_API_URL",
                    ),
                    api_key=SecretStr(legacy_key),
                    enabled=True,
                ),
            )
        self.ai_providers = parsed_providers

        # Hard guard: test environments can never send real external
        # email, even if EMAIL_PROVIDER=brevo is accidentally configured.
        if self.APP_ENV in ("test", "testing"):
            self.EMAIL_PROVIDER = "disabled"
            # Automated tests must not sleep against the public rate limit;
            # explicit overrides (if ever needed) are still respected.
            if "NOMINATIM_MIN_INTERVAL_SECONDS" not in self.model_fields_set:
                self.NOMINATIM_MIN_INTERVAL_SECONDS = 0.0
            if "NOMINATIM_RETRY_BACKOFF_SECONDS" not in self.model_fields_set:
                self.NOMINATIM_RETRY_BACKOFF_SECONDS = 0.0

        # Production startup validation: fail fast if the configured
        # provider is missing its required settings.
        if self.APP_ENV == "production":
            # JWT signing key must be strong enough to resist forgery.
            jwt_secret = (self.JWT_SECRET_KEY or "").strip()
            _weak_jwt_secrets = {
                "secret",
                "changeme",
                "change-me",
                "test-secret",
                "jwt-secret",
                "your-secret-key",
                "replace-with-a-secure-secret",
            }
            if len(jwt_secret) < 32 or jwt_secret.lower() in _weak_jwt_secrets:
                raise ValueError(
                    "JWT_SECRET_KEY must be at least 32 characters and must "
                    "not be a placeholder value in production."
                )

            # AI provider credentials must never travel over plain HTTP.
            ai_url = (self.AI_API_URL or "").strip()
            if ai_url and not ai_url.startswith("https://"):
                raise ValueError(
                    "AI_API_URL must use https:// in production."
                )
            for provider in self.ai_providers:
                if provider.enabled and not provider.api_url.startswith("https://"):
                    raise ValueError(
                        "Enabled AI provider API_URL must use https:// in "
                        f"production (provider {provider.name})."
                    )

            # Database connections to non-local hosts must be encrypted.
            db_host = (urlparse(self.DATABASE_URL).hostname or "").lower()
            is_local_db = (
                not db_host
                or _is_loopback_host(db_host)
                or self.DATABASE_URL.lower().startswith("sqlite")
                or self.DATABASE_URL.lower().startswith("unix:")
            )
            if not is_local_db:
                db_query = parse_qs(urlparse(self.DATABASE_URL).query)
                sslmode = (db_query.get("sslmode") or [""])[0].lower()
                if sslmode not in ("require", "verify-ca", "verify-full"):
                    raise ValueError(
                        "DATABASE_URL must set sslmode=require (or "
                        "verify-ca/verify-full) in production for non-local "
                        "database hosts."
                    )

            base_url = (self.NOMINATIM_BASE_URL or "").strip()
            if not base_url.startswith("https://"):
                raise ValueError(
                    "NOMINATIM_BASE_URL must use https:// in production."
                )
            user_agent = (self.NOMINATIM_USER_AGENT or "").strip()
            if not user_agent:
                raise ValueError(
                    "NOMINATIM_USER_AGENT is required in production."
                )
            if not any(
                marker in user_agent
                for marker in ("http://", "https://", "@", "(+")
            ):
                raise ValueError(
                    "NOMINATIM_USER_AGENT must include a contact URL or email "
                    "in production."
                )
            if self.NOMINATIM_MIN_INTERVAL_SECONDS < 1.0:
                raise ValueError(
                    "NOMINATIM_MIN_INTERVAL_SECONDS must be at least 1.0 in "
                    "production to honour the Nominatim usage policy."
                )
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

        # Fail safely when the administration portal is enabled with
        # missing or insecure configuration.
        if self.ADMIN_ENABLED:
            secret = (
                self.ADMIN_SESSION_SECRET.get_secret_value()
                if self.ADMIN_SESSION_SECRET
                else ""
            )
            if len(secret) < 32:
                raise ValueError(
                    "ADMIN_ENABLED requires ADMIN_SESSION_SECRET with at least "
                    "32 characters."
                )
            if secret == self.JWT_SECRET_KEY:
                raise ValueError(
                    "ADMIN_SESSION_SECRET must differ from JWT_SECRET_KEY."
                )
            try:
                ZoneInfo(self.ADMIN_REPORTING_TIMEZONE)
            except (ZoneInfoNotFoundError, ValueError):
                raise ValueError(
                    "ADMIN_REPORTING_TIMEZONE is not a valid IANA timezone."
                )
            if self.APP_ENV == "production" and self.ADMIN_COOKIE_SECURE is False:
                raise ValueError(
                    "ADMIN_COOKIE_SECURE cannot be false in production."
                )
        return self

    # ==========================
    # Authentication abuse protection
    # ==========================

    # Sliding-window limits for auth endpoints. State is per process
    # (see app/core/rate_limit.py); the limits still stop online
    # password/OTP guessing in a single-instance deployment.
    AUTH_LOGIN_MAX_ATTEMPTS: int = Field(default=10, ge=1, le=1000)
    AUTH_LOGIN_WINDOW_SECONDS: int = Field(default=300, ge=10, le=86400)
    AUTH_OTP_MAX_ATTEMPTS: int = Field(default=10, ge=1, le=1000)
    AUTH_OTP_WINDOW_SECONDS: int = Field(default=900, ge=10, le=86400)
    AUTH_EMAIL_MAX_REQUESTS: int = Field(default=5, ge=1, le=1000)
    AUTH_EMAIL_WINDOW_SECONDS: int = Field(default=900, ge=10, le=86400)
    AUTH_REGISTER_MAX_ATTEMPTS: int = Field(default=60, ge=1, le=10000)
    AUTH_REGISTER_WINDOW_SECONDS: int = Field(default=3600, ge=10, le=86400)

    # ==========================
    # JWT
    # ==========================

    JWT_SECRET_KEY: str
    JWT_ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 30
    # Long-lived refresh credential; access tokens stay short-lived.
    REFRESH_TOKEN_EXPIRE_DAYS: int = 30

    # ==========================
    # AI
    # ==========================

    # Legacy fields are parsed into a provider, never a direct fallback. New
    # deployments configure one or more numbered providers instead:
    #   AI_PROVIDER_<n>_NAME / API_URL / API_KEY / ENABLED / APPROVED
    AI_API_URL: str | None = Field(None,repr=False)
    AI_API_KEY: SecretStr | None = Field(None,repr=False,exclude=True)
    AI_MODEL: str | None = None

    # Validated, deduplicated provider configurations. Never included in
    # repr/serialization and never written to logs.
    ai_providers: tuple[AIProviderConfig, ...] = Field(
        default_factory=tuple,
        exclude=True,
        repr=False,
    )

    # Variable-name-only warnings for incomplete enabled providers
    # (excluded from routing). Never contains secret values.
    ai_provider_warnings: tuple[str, ...] = Field(
        default_factory=tuple,
        exclude=True,
        repr=False,
    )

    AI_GATEWAY_COMBO_NAME: Literal["farmmate-auto"] = AI_GATEWAY_COMBO_NAME

    # All application requests go through the same virtual Combo.
    AI_AUTO_DISCOVERY: bool = True
    # Automatic benchmarking is off: model discovery/display never depend on
    # it. Benchmarks run only when explicitly requested (Admin Portal).
    AI_AUTO_BENCHMARK: bool = False
    AI_MODEL_REFRESH_HOURS: float = Field(default=6.0, ge=0.1, le=168.0)
    AI_BENCHMARK_INTERVAL_HOURS: float = Field(default=24.0, ge=1.0, le=720.0)
    AI_FREE_ONLY: bool = True
    AI_ROUTING_STRATEGY: str = "adaptive_round_robin"
    AI_MAX_ATTEMPTS: int = Field(default=3, ge=1, le=5)
    AI_CONNECT_TIMEOUT: float = Field(default=5.0, gt=0.0, le=30.0)
    AI_ATTEMPT_TIMEOUT: float = Field(default=12.0, gt=0.0, le=60.0)
    AI_CIRCUIT_BREAKER_ENABLED: bool = True
    AI_FAILURE_THRESHOLD: int = Field(default=3, ge=1, le=20)
    AI_MODEL_COOLDOWN: float = Field(default=60.0, ge=1.0, le=3600.0)
    AI_MAX_CONCURRENT_REQUESTS: int = Field(default=10, ge=1, le=100)
    AI_MAX_QUEUE_SIZE: int = Field(default=50, ge=0, le=1000)
    AI_QUEUE_TIMEOUT: float = Field(default=5.0, gt=0.0, le=30.0)
    # Bounded automated benchmarking budget (quota protection).
    AI_BENCHMARK_MAX_MODELS_PER_RUN: int = Field(default=5, ge=1, le=50)
    AI_BENCHMARK_MAX_DAILY_CALLS: int = Field(default=90, ge=1, le=10000)
    AI_GATEWAY_BACKGROUND_ENABLED: bool = True
    # Bounded metadata-only discovery on backend startup; disabled in test/testing.
    AI_DISCOVERY_ON_STARTUP: bool = True
    AI_DISCOVERY_MAX_RETRIES: int = Field(default=2, ge=0, le=5)
    AI_DISCOVERY_BACKOFF_SECONDS: float = Field(default=0.5, ge=0.0, le=5.0)
    AI_GATEWAY_METRICS_RETENTION_DAYS: int = Field(default=14, ge=1, le=365)
    AI_GATEWAY_ADMIN_REFRESH_MIN_INTERVAL_SECONDS: int = Field(default=60, ge=1, le=3600)

    @field_validator("AI_ROUTING_STRATEGY")
    @classmethod
    def _validate_ai_routing_strategy(cls, value: str) -> str:
        normalized = (value or "").strip().lower()
        allowed = {"adaptive_round_robin"}
        if normalized not in allowed:
            raise ValueError(
                "AI_ROUTING_STRATEGY must be one of: " + ", ".join(sorted(allowed)) + "."
            )
        return normalized

    AI_TEMPERATURE: float = Field(0.2,ge=0,le=2)
    AI_MAX_TOKENS: int = Field(2500,ge=1,le=65536)
    # Per-attempt HTTP timeout for the legacy path. For the gateway this
    # value also caps the overall logical-request deadline (see
    # ai_gateway_total_timeout_seconds).
    AI_REQUEST_TIMEOUT: float = Field(30,gt=0,le=70)

    # Hard deadline for one logical AI operation, INCLUDING retries and
    # backoff. Must stay below the Flutter AI receive timeout (75 s) so the
    # backend always finishes (or returns a controlled error) first.
    AI_TOTAL_TIMEOUT: float = Field(default=55.0, gt=0.0, le=70.0)

    # Provider-specific payload compatibility:
    #   max_tokens | max_completion_tokens | none
    # Some newer OpenAI-compatible providers reject `max_tokens`.
    AI_MAX_TOKENS_FIELD: str = "max_tokens"

    # Some reasoning models reject `temperature`; set false to omit it.
    AI_TEMPERATURE_ENABLED: bool = True

    @field_validator("AI_MAX_TOKENS_FIELD")
    @classmethod
    def _validate_ai_max_tokens_field(cls, value: str) -> str:
        normalized = (value or "").strip().lower()
        allowed = {"max_tokens", "max_completion_tokens", "none"}
        if normalized not in allowed:
            raise ValueError(
                "AI_MAX_TOKENS_FIELD must be one of: "
                "max_tokens, max_completion_tokens, none."
            )
        return normalized

    CROP_PLAN_MAX_TOKENS: int = 6000

    # ==========================
    # Weather (WeatherAPI.com)
    # ==========================

    # API key for https://www.weatherapi.com/ (forecast API).
    # Read from the WEATHERAPI_API_KEY environment variable only.
    WEATHERAPI_API_KEY: SecretStr | None = None

    # Number of forecast days requested from WeatherAPI (1-3 supported by
    # its standard forecast endpoint). Keep at the plan's supported value.
    WEATHER_FORECAST_DAYS: int = Field(default=1, ge=1, le=3)

    # ==========================
    # OpenStreetMap Nominatim
    # ==========================

    # Usage policy: https://operations.osmfoundation.org/policies/nominatim/
    # Production deployments must identify the app with a contact URL/email,
    # stay at or below one request per second, and should cache responses.
    NOMINATIM_BASE_URL: str = Field(
        default="https://nominatim.openstreetmap.org",
        min_length=1,
    )
    NOMINATIM_USER_AGENT: str = Field(
        default="FarmMateAI/1.0 (+farmmate.in)",
        min_length=1,
    )
    NOMINATIM_MIN_INTERVAL_SECONDS: float = Field(default=1.0, ge=0.0)
    NOMINATIM_TIMEOUT_SECONDS: float = Field(default=10.0, gt=0.0, le=60.0)
    NOMINATIM_CACHE_TTL_SECONDS: int = Field(default=30 * 60, ge=60)
    NOMINATIM_MAX_RETRIES: int = Field(default=2, ge=0, le=4)
    NOMINATIM_RETRY_BACKOFF_SECONDS: float = Field(default=0.5, ge=0.0)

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
    # Persistent scheduler (Phase 05/06)
    # ==========================

    # UTC dispatcher tick interval; each tick recovers stale leases,
    # generates due runs, claims a batch, and executes them.
    SCHEDULER_INTERVAL_SECONDS: int = 60

    # Whether the background scheduler dispatcher may run.
    # Disabled by default in local development to prevent unintended
    # scheduled work against the shared application database.
    SCHEDULER_ENABLED: bool = False

    # Manual scheduler trigger/diagnostics endpoints. They operate on
    # the whole platform, so they are disabled in production unless
    # explicitly enabled.
    SCHEDULER_MANUAL_RUN_ENABLED: bool | None = None

    # Max schedules considered for generation per tick (bounds a
    # backlog after downtime — the rest naturally wait for the next tick).
    SCHEDULER_MAX_GENERATE_PER_TICK: int = 200

    # Execution batch size claimed per tick.
    SCHEDULER_BATCH_SIZE: int = 10

    # Max executions running in parallel within one tick.
    SCHEDULER_MAX_CONCURRENCY: int = 4

    # Execution lease duration; a claimed run must finish (or renew)
    # before this expires or another worker may reclaim it.
    SCHEDULER_LEASE_SECONDS: int = 300

    # How often a long-running execution renews its lease.
    SCHEDULER_LEASE_RENEW_SECONDS: int = 60

    # ==========================
    # Notification outbox (Phase 07)
    # ==========================

    # Dispatch runs inside the scheduler tick: each tick proposes a batch
    # of due outbox records (FOR UPDATE SKIP LOCKED) to the dispatcher's
    # existing claim/lease/fencing machinery.
    NOTIFICATION_OUTBOX_BATCH_SIZE: int = 50

    # Farm-local hour (0-23) for date-only activity reminders and the
    # daily activity summary. Date-only activities carry no user-chosen
    # time; this is the documented default reminder hour.
    NOTIFICATION_DAILY_REMINDER_HOUR: int = 7

    # Days a relevant pending notification may still deliver after its
    # scheduled instant (catch-up window for restarts/downtime).
    NOTIFICATION_CATCHUP_WINDOW_DAYS: int = 2

    # ==========================
    # Environment configuration
    # ==========================

    # Dotenv files are preloaded above (app-env aware); real
    # environment variables set by the shell/scripts/Render are
    # read here with the highest priority.
    model_config = SettingsConfigDict(
        env_file_encoding="utf-8",
        extra="ignore",
        # Validation errors must never echo configured values: Settings
        # holds database URLs, API keys and signing secrets.
        hide_input_in_errors=True,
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

    @property
    def allowed_origins_list(self) -> list[str]:
        return [entry for entry in self.ALLOWED_ORIGINS.split(",") if entry]

    @property
    def trusted_hosts_list(self) -> list[str]:
        return [entry.strip() for entry in self.TRUSTED_HOSTS.split(",") if entry.strip()]

    @property
    def scheduler_manual_run_allowed(self) -> bool:
        if self.SCHEDULER_MANUAL_RUN_ENABLED is not None:
            return self.SCHEDULER_MANUAL_RUN_ENABLED
        return not self.is_production

    @model_validator(mode="after")
    def _validate_ai_gateway_timeouts(self):
        if self.AI_CONNECT_TIMEOUT > self.AI_ATTEMPT_TIMEOUT:
            raise ValueError(
                "AI_CONNECT_TIMEOUT must not exceed AI_ATTEMPT_TIMEOUT."
            )
        if self.AI_ATTEMPT_TIMEOUT > self.AI_TOTAL_TIMEOUT:
            raise ValueError(
                "AI_ATTEMPT_TIMEOUT must not exceed AI_TOTAL_TIMEOUT."
            )
        if not self.AI_FREE_ONLY or self.AI_ATTEMPT_TIMEOUT>self.AI_REQUEST_TIMEOUT or self.AI_QUEUE_TIMEOUT>=self.ai_gateway_total_timeout_seconds:
            raise ValueError("Require AI_FREE_ONLY=true and queue/attempt within request deadline")
        return self

    @property
    def ai_gateway_total_timeout_seconds(self) -> float:
        """Overall monotonic deadline for one logical gateway request.

        Capped by both the legacy hard deadline and AI_REQUEST_TIMEOUT,
        so the spec template (AI_REQUEST_TIMEOUT=30) yields a 30 s
        overall budget including queueing, attempts and backoff.
        """
        return min(self.AI_TOTAL_TIMEOUT, float(self.AI_REQUEST_TIMEOUT))

    @property
    def ai_gateway_engaged(self) -> bool:
        """True when requests resolve through the farmmate-auto combo."""
        return bool(self.ai_providers or self.ai_provider_warnings)

    @property
    def ai_gateway_background_enabled(self) -> bool:
        """Background discovery honors the production-only scheduler guard."""
        if not self.AI_GATEWAY_BACKGROUND_ENABLED or not self.ai_gateway_engaged:
            return False
        if self.APP_ENV in ("test", "testing"):
            return False
        return self.is_production or self.SCHEDULER_ENABLED or _is_loopback_host(urlparse(self.DATABASE_URL).hostname or "")

    @property
    def ai_discovery_startup_enabled(self) -> bool:
        """Startup metadata discovery never runs in automated test environments."""
        return (
            self.AI_DISCOVERY_ON_STARTUP
            and self.APP_ENV not in ("test", "testing")
            and self.ai_gateway_background_enabled
        )

    @property
    def admin_session_secret(self) -> str:
        """Raw admin secret; only valid when ADMIN_ENABLED is true."""
        if not self.ADMIN_SESSION_SECRET:
            raise RuntimeError(
                "ADMIN_SESSION_SECRET is not configured."
            )
        return self.ADMIN_SESSION_SECRET.get_secret_value()

    @property
    def admin_cookie_secure(self) -> bool:
        if self.ADMIN_COOKIE_SECURE is not None:
            return self.ADMIN_COOKIE_SECURE
        return self.is_production


settings = Settings()
