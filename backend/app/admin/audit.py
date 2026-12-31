"""Append-only administrative audit logging.

Rules enforced here:

* Only safe metadata is persisted - never passwords, hashes, OTPs,
  session tokens, authorization headers or full user records.
* Audit rows have no foreign keys to the entities they describe, so
  they survive user (and administrator) deletion.
* Mutating services add the audit row inside the same database
  transaction as the mutation, so both commit or neither does.
"""

from __future__ import annotations

from uuid import UUID

from sqlalchemy.orm import Session

from app.admin.models import AdminAuditLog

# ============================================================
# ACTION CATALOG
# ============================================================

ADMIN_LOGIN_SUCCEEDED = "admin.login.succeeded"
ADMIN_LOGIN_FAILED = "admin.login.failed"
ADMIN_LOGIN_RATE_LIMITED = "admin.login.rate_limited"
ADMIN_LOGOUT = "admin.logout"
ADMIN_REAUTH_FAILED = "admin.reauth.failed"
ADMIN_PASSWORD_RESET_BY_OPERATOR = "admin.password_reset_by_operator"
ADMIN_RBAC_PERMISSIONS_SEEDED = "admin.rbac_permissions_seeded"
ADMIN_MFA_ENROLLMENT_SECRET_ROTATED_BY_OPERATOR = (
    "admin.mfa.enrollment_secret_rotated_by_operator"
)

ADMIN_MFA_CHALLENGE_ISSUED = "admin.mfa.challenge_issued"
ADMIN_MFA_CHALLENGE_SUCCEEDED = "admin.mfa.challenge_succeeded"
ADMIN_MFA_CHALLENGE_FAILED = "admin.mfa.challenge_failed"
ADMIN_MFA_RATE_LIMITED = "admin.mfa.rate_limited"
ADMIN_MFA_RECOVERY_USED = "admin.mfa.recovery_used"
ADMIN_MFA_ENABLED = "admin.mfa.enabled"
ADMIN_MFA_DISABLED = "admin.mfa.disabled"
ADMIN_MFA_RECOVERY_REGENERATED = "admin.mfa.recovery_regenerated"

USER_CREATED = "user.created"
USER_UPDATED = "user.updated"
USER_SUSPENDED = "user.suspended"
USER_ENABLED = "user.enabled"
USER_DELETED = "user.deleted"
USER_PASSWORD_RECOVERY = "user.password_recovery"
USER_VERIFICATION_RESENT = "user.verification_resent"
USER_SESSIONS_REVOKED = "user.sessions_revoked"
USER_EMAIL_DELIVERY = "user.email_delivery"

USERS_EXPORTED = "users.exported"

AI_GATEWAY_DISCOVERY_REFRESHED = "ai_gateway.discovery_refreshed"
AI_GATEWAY_BENCHMARK_RUN = "ai_gateway.benchmark_run"
AI_GATEWAY_MODEL_TOGGLED = "ai_gateway.model_toggled"
AI_GATEWAY_PROVIDER_APPROVAL_CHANGED = "ai_gateway.provider_approval_changed"
AI_GATEWAY_CIRCUIT_RESET = "ai_gateway.circuit_reset"
AI_GATEWAY_PROVIDER_CONNECTIVITY_CHECKED = "ai_gateway.provider_connectivity_checked"
AI_GATEWAY_CONFIGURATION_RELOADED = "ai_gateway.configuration_reloaded"
AI_GATEWAY_PLAYGROUND_EXECUTED = "ai_gateway.playground_executed"

UNAUTHORIZED_ACTION = "admin.unauthorized_action"

ACTION_LABELS: dict[str, str] = {
    ADMIN_LOGIN_SUCCEEDED: "Administrator signed in",
    ADMIN_LOGIN_FAILED: "Administrator sign-in failed",
    ADMIN_LOGIN_RATE_LIMITED: "Sign-in blocked by rate limit",
    ADMIN_LOGOUT: "Administrator signed out",
    ADMIN_REAUTH_FAILED: "Re-authentication failed",
    ADMIN_PASSWORD_RESET_BY_OPERATOR: "Administrator password reset by operator",
    ADMIN_RBAC_PERMISSIONS_SEEDED: "Administrator RBAC permissions seeded by operator",
    ADMIN_MFA_ENROLLMENT_SECRET_ROTATED_BY_OPERATOR: (
        "Unconfirmed MFA enrollment secret rotated by operator"
    ),
    ADMIN_MFA_CHALLENGE_ISSUED: "MFA challenge issued",
    ADMIN_MFA_CHALLENGE_SUCCEEDED: "MFA challenge succeeded",
    ADMIN_MFA_CHALLENGE_FAILED: "MFA challenge failed",
    ADMIN_MFA_RATE_LIMITED: "MFA challenge blocked by rate limit",
    ADMIN_MFA_RECOVERY_USED: "MFA recovery code used",
    ADMIN_MFA_ENABLED: "MFA enabled",
    ADMIN_MFA_DISABLED: "MFA disabled",
    ADMIN_MFA_RECOVERY_REGENERATED: "MFA recovery codes regenerated",
    USER_CREATED: "User created",
    USER_UPDATED: "User updated",
    USER_SUSPENDED: "User suspended",
    USER_ENABLED: "User enabled",
    USER_DELETED: "User deleted",
    USER_PASSWORD_RECOVERY: "Password recovery initiated",
    USER_VERIFICATION_RESENT: "Verification email resent",
    USER_SESSIONS_REVOKED: "Authentication sessions revoked",
    USER_EMAIL_DELIVERY: "Account email delivery",
    USERS_EXPORTED: "User records exported",
    AI_GATEWAY_DISCOVERY_REFRESHED: "AI gateway model inventory refresh requested",
    AI_GATEWAY_BENCHMARK_RUN: "AI gateway benchmark requested",
    AI_GATEWAY_MODEL_TOGGLED: "AI gateway model eligibility toggled",
    AI_GATEWAY_PROVIDER_APPROVAL_CHANGED: "AI gateway provider approval changed",
    AI_GATEWAY_CIRCUIT_RESET: "AI gateway circuit breaker reset",
    AI_GATEWAY_PROVIDER_CONNECTIVITY_CHECKED: "AI gateway provider connectivity checked",
    AI_GATEWAY_CONFIGURATION_RELOADED: "AI gateway provider configuration reloaded",
    AI_GATEWAY_PLAYGROUND_EXECUTED: "AI gateway Playground synthetic test executed",
    UNAUTHORIZED_ACTION: "Unauthorized action attempted",
}

OUTCOME_SUCCESS = "SUCCESS"
OUTCOME_FAILURE = "FAILURE"
OUTCOME_DENIED = "DENIED"


def record_audit(
    db: Session,
    *,
    action: str,
    admin_user_id: UUID | None = None,
    admin_email: str | None = None,
    target_entity_type: str | None = None,
    target_entity_id: str | None = None,
    outcome: str = OUTCOME_SUCCESS,
    reason: str | None = None,
    request_id: str | None = None,
    changed_fields: dict | None = None,
) -> AdminAuditLog:
    """Add an audit row to the current transaction (never commits)."""
    entry = AdminAuditLog(
        admin_user_id=admin_user_id,
        admin_email=admin_email,
        action=action,
        target_entity_type=target_entity_type,
        target_entity_id=(
            str(target_entity_id) if target_entity_id is not None else None
        ),
        outcome=outcome,
        reason=reason,
        request_id=request_id,
        changed_fields=changed_fields,
    )
    db.add(entry)
    return entry


def action_label(action: str) -> str:
    return ACTION_LABELS.get(action, action)
