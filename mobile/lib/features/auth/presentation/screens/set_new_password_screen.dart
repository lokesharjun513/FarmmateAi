import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../data/auth_error_mapper.dart';
import '../../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

class SetNewPasswordScreen extends StatefulWidget {
  const SetNewPasswordScreen({
    super.key,
    this.resetToken = '',
    this.expiresAt = '',
    this.email = '',
    this.now = DateTime.now,
  });

  final String resetToken;
  final String expiresAt;
  final String email;

  /// Clock used to evaluate the reset-session expiry.
  ///
  /// Defaults to [DateTime.now]; tests inject a deterministic clock.
  final DateTime Function() now;

  @override
  State<SetNewPasswordScreen> createState() => _SetNewPasswordScreenState();
}

class _SetNewPasswordScreenState extends State<SetNewPasswordScreen>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _passwordFocusNode = FocusNode();
  final _confirmPasswordFocusNode = FocusNode();
  bool _isSubmitting = false;
  bool _reduceMotion = false;

  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;

  DateTime? _expiresAtUtc;
  Timer? _expiryTimer;
  int _remainingSeconds = 0;
  bool _sessionExpired = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeExpiry();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_reduceMotion) {
        // Animation started via didChangeDependencies
      }
    });
  }

  void _initializeExpiry() {
    final raw = widget.expiresAt.trim();
    final parsed = raw.isEmpty ? null : DateTime.tryParse(raw);
    if (parsed == null) {
      _expiresAtUtc = null;
      _remainingSeconds = 0;
      _sessionExpired = true;
      return;
    }

    _expiresAtUtc = parsed.toUtc();
    _syncExpiry(notify: false);
    if (!_sessionExpired) {
      _expiryTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _onExpiryTick(),
      );
    }
  }

  void _onExpiryTick() {
    if (!mounted) return;
    if (_sessionExpired || _remainingSeconds <= 0) {
      _expiryTimer?.cancel();
      _expiryTimer = null;
      setState(() {
        _remainingSeconds = 0;
        _sessionExpired = true;
      });
      return;
    }

    final next = _remainingSeconds - 1;
    final expired = next <= 0;
    if (expired) {
      _expiryTimer?.cancel();
      _expiryTimer = null;
    }
    setState(() {
      _remainingSeconds = next;
      _sessionExpired = expired;
    });
  }

  void _syncExpiry({bool notify = true}) {
    final expiry = _expiresAtUtc;
    if (expiry == null) {
      _remainingSeconds = 0;
      _sessionExpired = true;
      if (notify && mounted) setState(() {});
      return;
    }

    final remainingMs = expiry.difference(widget.now().toUtc()).inMilliseconds;
    final remaining = remainingMs <= 0 ? 0 : (remainingMs / 1000).ceil();
    final expired = remaining <= 0;

    if (expired && _expiryTimer != null) {
      _expiryTimer!.cancel();
      _expiryTimer = null;
    }

    if (!notify) {
      _remainingSeconds = remaining;
      _sessionExpired = expired;
      return;
    }

    if (!mounted) return;
    setState(() {
      _remainingSeconds = remaining;
      _sessionExpired = expired;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _syncExpiry();
    if (!_sessionExpired && _expiryTimer == null) {
      _expiryTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _onExpiryTick(),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiryTimer?.cancel();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    _passwordFocusNode.dispose();
    _confirmPasswordFocusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (reduceMotion == _reduceMotion) {
      return;
    }

    _reduceMotion = reduceMotion;
  }

  // ─── Actions ─────────────────────────────────────────────────────────

  Future<void> _handleResetPassword() async {
    final l10n = context.l10n;

    if (_isSubmitting) {
      return;
    }

    if (_sessionExpired || _expiresAtUtc == null) {
      _syncExpiry();
      _showError(l10n.t('setPasswordExpiredMessage'));
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    final authProvider = context.read<AuthProvider>();

    try {
      final result = await authProvider.resetPassword(
        resetToken: widget.resetToken,
        newPassword: _newPasswordController.text,
      );

      if (!mounted) return;

      if (result['success'] == true || result['status'] == 'success') {
        // Password reset successful - navigate to password changed screen
        context.go('/password-changed');
      } else {
        // Failed reset - show error
        if (!mounted) return;
        _showError(
          AuthErrorMapper.messageForResult(
            result,
            unknownMessage: l10n.t('setPasswordFailed'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      _showError(
        AuthErrorMapper.messageFor(
          e,
          unknownMessage: l10n.t('setPasswordFailed'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  void _restartReset() {
    final authProvider = context.read<AuthProvider>();
    authProvider.clearError();
    final email = widget.email.trim();
    context.go(
      '/forgot-password',
      extra: email.isEmpty ? null : {'email': email},
    );
  }

  void _showError(String message) {
    if (!mounted) return;
    final colors = context.colors;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(color: Colors.white)),
        behavior: SnackBarBehavior.floating,
        backgroundColor: colors.critical,
      ),
    );
  }

  // ─── Build ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final isLoading = _isSubmitting || authProvider.isLoading;
    final l10n = context.l10n;

    return AuthScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AuthHeader(
            onBack: () =>
                context.go('/verify-otp', extra: {'email': widget.email}),
          ),

          const SizedBox(height: FarmMateMetrics.s6),

          // Heading
          Center(child: AuthTitle(l10n.t('setPasswordTitle'), center: true)),

          const SizedBox(height: FarmMateMetrics.s2),

          // Subtitle
          Center(
            child: AuthSubtitle(
              l10n.t('setPasswordSubtitle'),
              center: true,
              maxWidth: 300,
            ),
          ),

          const SizedBox(height: FarmMateMetrics.s7),

          // Form card
          AuthCard(
            child: AutofillGroup(
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Reset token expiry notice
                    _buildExpiryNotice(l10n),

                    const SizedBox(height: FarmMateMetrics.s6),

                    // New password field
                    _buildNewPasswordField(authProvider, isLoading),

                    const SizedBox(height: FarmMateMetrics.s4),

                    // Confirm password field
                    _buildConfirmPasswordField(authProvider, isLoading),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: FarmMateMetrics.s6),

          // Change Password button
          AuthPrimaryButton(
            label: l10n.t('setPasswordChange'),
            loadingLabel: l10n.t('setPasswordUpdating'),
            isLoading: isLoading,
            onPressed: _sessionExpired ? null : _handleResetPassword,
          ),

          const SizedBox(height: FarmMateMetrics.s5),

          // Footer link
          AuthFooter(
            prompt: l10n.t('setPasswordRemember'),
            actionLabel: l10n.t('setPasswordBackToSignIn'),
            onPressed: isLoading ? null : () => context.go('/login'),
          ),

          const SizedBox(height: FarmMateMetrics.s6),

          // Brand chips
          const Center(child: BrandChips()),

          const SizedBox(height: FarmMateMetrics.s7),
        ],
      ),
    );
  }

  // ─── Fields ─────────────────────────────────────────────────────────

  String _countdownText(AppLocalizations l10n) {
    final minutes = _remainingSeconds ~/ 60;
    final seconds = _remainingSeconds % 60;
    final time =
        '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';

    return l10n.t('setPasswordCountdown', {'time': time});
  }

  Widget _buildExpiryNotice(AppLocalizations l10n) {
    final colors = context.colors;
    final expiredOrInvalid = _sessionExpired || _expiresAtUtc == null;

    return Container(
      padding: const EdgeInsets.all(FarmMateMetrics.s3),
      decoration: BoxDecoration(
        color: expiredOrInvalid
            ? colors.critical.withValues(alpha: 0.08)
            : colors.primaryAction.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: expiredOrInvalid
            ? Border.all(color: colors.critical.withValues(alpha: 0.22))
            : null,
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                expiredOrInvalid
                    ? Icons.error_outline_rounded
                    : Icons.timer_outlined,
                size: 16,
                color: expiredOrInvalid
                    ? colors.critical
                    : colors.primaryAction,
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  expiredOrInvalid
                      ? l10n.t('setPasswordExpired')
                      : _countdownText(l10n),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: expiredOrInvalid
                        ? colors.critical
                        : colors.primaryAction,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (expiredOrInvalid) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: _isSubmitting ? null : _restartReset,
              style: TextButton.styleFrom(foregroundColor: colors.critical),
              child: Text(l10n.t('setPasswordRestart')),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNewPasswordField(AuthProvider authProvider, bool isLoading) {
    final colors = context.colors;
    final l10n = context.l10n;

    return TextFormField(
      controller: _newPasswordController,
      enabled: !isLoading,
      focusNode: _passwordFocusNode,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.password],
      textCapitalization: TextCapitalization.none,
      autocorrect: false,
      enableSuggestions: false,
      maxLength: 128,
      obscureText: _obscureNewPassword,
      decoration: InputDecoration(
        labelText: l10n.t('setPasswordNewLabel'),
        hintText: l10n.t('setPasswordNewHint'),
        prefixIcon: const Icon(Icons.lock_outlined),
        counterText: '',
        fillColor: colors.surfaceSecondary,
        suffixIcon: IconButton(
          onPressed: isLoading ? null : _toggleNewPasswordVisibility,
          tooltip: _obscureNewPassword
              ? l10n.t('authShowPassword')
              : l10n.t('authHidePassword'),
          icon: Icon(
            _obscureNewPassword
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
          ),
        ),
      ),
      validator: (value) {
        final password = value?.trim() ?? '';

        if (password.isEmpty) {
          return l10n.t('setPasswordEmpty');
        }

        if (password.length < 8) {
          return l10n.t('authPasswordMinLength');
        }

        return null;
      },
      onFieldSubmitted: (_) {
        if (!isLoading) {
          FocusScope.of(context).nextFocus();
        }
      },
    );
  }

  Widget _buildConfirmPasswordField(AuthProvider authProvider, bool isLoading) {
    final colors = context.colors;
    final l10n = context.l10n;

    return TextFormField(
      controller: _confirmPasswordController,
      enabled: !isLoading,
      focusNode: _confirmPasswordFocusNode,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: TextInputAction.done,
      autofillHints: const [AutofillHints.password],
      textCapitalization: TextCapitalization.none,
      autocorrect: false,
      enableSuggestions: false,
      maxLength: 128,
      obscureText: _obscureConfirmPassword,
      decoration: InputDecoration(
        labelText: l10n.t('setPasswordConfirmLabel'),
        hintText: l10n.t('setPasswordConfirmHint'),
        prefixIcon: const Icon(Icons.lock_outlined),
        counterText: '',
        fillColor: colors.surfaceSecondary,
        suffixIcon: IconButton(
          onPressed: isLoading ? null : _toggleConfirmPasswordVisibility,
          tooltip: _obscureConfirmPassword
              ? l10n.t('authShowPassword')
              : l10n.t('authHidePassword'),
          icon: Icon(
            _obscureConfirmPassword
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
          ),
        ),
      ),
      validator: (value) {
        final password = value?.trim() ?? '';

        if (password.isEmpty) {
          return l10n.t('authConfirmPasswordEmpty');
        }

        final newPassword = _newPasswordController.text.trim();

        if (password != newPassword) {
          return l10n.t('authPasswordsMismatch');
        }

        return null;
      },
      onFieldSubmitted: (_) {
        if (!isLoading) {
          _handleResetPassword();
        }
      },
    );
  }

  // ─── Password visibility toggles ─────────────────────────────────────

  void _toggleNewPasswordVisibility() {
    if (!mounted) return;
    setState(() {
      _obscureNewPassword = !_obscureNewPassword;
    });
  }

  void _toggleConfirmPasswordVisibility() {
    if (!mounted) return;
    setState(() {
      _obscureConfirmPassword = !_obscureConfirmPassword;
    });
  }
}
