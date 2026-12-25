import 'package:mobile/app/theme/farm_motion.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../shared/widgets/ios/ios_states.dart';
import '../../data/auth_error_mapper.dart';
import '../../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

/// Verify OTP screen for the password reset flow.
class VerifyOtpsScreen extends StatefulWidget {
  const VerifyOtpsScreen({
    super.key,
    required this.initialEmail,
    this.maskedEmail,
    this.deliveryStatus,
  });

  /// The original account identifier (email or mobile) used for
  /// verification/resend API requests.
  final String initialEmail;

  /// Server-provided masked email for display only. Never derived from the
  /// identifier client-side.
  final String? maskedEmail;

  /// Delivery outcome reported by the forgot-password request, if any.
  final String? deliveryStatus;

  @override
  State<VerifyOtpsScreen> createState() => _VerifyOtpsScreenState();
}

class _VerifyOtpsScreenState extends State<VerifyOtpsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _otpController = TextEditingController();
  final _otpFocusNode = FocusNode();

  bool _isVerifying = false;
  bool _isResending = false;
  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    _otpController.addListener(_onCodeChanged);
    // Auto-request focus after frame renders
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _otpFocusNode.requestFocus();
      // Initialize cooldown from the server deadline passed via navigation,
      // so the countdown survives navigating back to this screen.
      final extra = GoRouterState.of(context).extra;
      if (extra is Map && extra['resend_cooldown_until'] != null) {
        _applyBackendCooldown(extra['resend_cooldown_until']);
      }
    });
  }

  @override
  void dispose() {
    _otpController.removeListener(_onCodeChanged);
    _otpController.dispose();
    _otpFocusNode.dispose();
    _cooldownTimer?.cancel();
    super.dispose();
  }

  // ─── Derived / state helpers ──────────────────────────────────────────────

  bool get _hasSixDigits => _otpController.text.length == 6;

  String? get _maskedEmail {
    final value = widget.maskedEmail?.trim();
    if (value == null || value.isEmpty) {
      return null;
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)) {
      return null;
    }
    return value;
  }

  String? get _deliveryWarning {
    final l10n = context.l10n;

    switch (widget.deliveryStatus) {
      case 'failed':
        return l10n.t('verifyResetDeliveryFailed');
      case 'disabled':
        return l10n.t('authDeliveryDisabled');
      default:
        return null;
    }
  }

  void _onCodeChanged() {
    if (!mounted) return;
    setState(() {
      _inlineError = null;
    });
  }

  // ─── Actions ───────────────────────────────────────────────────────────────

  Future<void> _handleVerifyOtp() async {
    if (_isVerifying || !_hasSixDigits) return;

    setState(() {
      _isVerifying = true;
      _inlineError = null;
    });

    final authProvider = context.read<AuthProvider>();

    try {
      final result = await authProvider.verifyResetOtp(
        email: widget.initialEmail,
        otp: _otpController.text,
      );

      if (!mounted) return;

      if (result['data'] != null &&
          result['data']['reset_authorization'] != null) {
        // Success — navigate with the reset authorization and expiry.
        context.go(
          '/set-new-password',
          extra: {
            'reset_token': result['data']['reset_authorization'],
            'expires_at': result['data']['expires_at'],
            'email': widget.initialEmail,
          },
        );
      } else {
        // The OTP stays in place so the user can correct a typo.
        final msg = _friendlyVerifyError(result);
        setState(() => _inlineError = msg);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _inlineError = AuthErrorMapper.messageFor(e));
      }
    } finally {
      if (mounted) setState(() => _isVerifying = false);
    }
  }

  String _friendlyVerifyError(Map<String, dynamic> result) {
    return AuthErrorMapper.messageForResult(result);
  }

  Future<void> _handleResendOtp() async {
    if (_isResending || _cooldownSeconds > 0) return;

    setState(() {
      _isResending = true;
      _inlineError = null;
    });

    final authProvider = context.read<AuthProvider>();
    final l10n = context.l10n;

    try {
      final result = await authProvider.resendResetOtp(
        email: widget.initialEmail,
      );

      if (!mounted) return;

      final data = result['data'];
      final status = data is Map
          ? (data['status'] ?? result['status'])
          : result['status'];
      final deliveryStatus = data is Map
          ? data['delivery_status']
          : result['delivery_status'];

      if (status == 'cooldown') {
        final raw = data is Map ? data['resend_cooldown_until'] : null;
        _applyBackendCooldown(raw);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.t('authWaitBeforeResend')),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else if (status == 'error' || result['detail'] != null) {
        setState(() => _inlineError = AuthErrorMapper.messageForResult(result));
      } else if (deliveryStatus == 'failed') {
        setState(() => _inlineError = l10n.t('verifyResetDeliveryFailed'));
      } else if (deliveryStatus == 'disabled') {
        setState(() => _inlineError = l10n.t('authDeliveryDisabled'));
      } else if (deliveryStatus == 'accepted' || deliveryStatus == 'queued') {
        // Success — restart cooldown and clear the previous OTP.
        _otpController.clear();
        _inlineError = null;
        _startCooldown(seconds: 60);
        final queued = deliveryStatus == 'queued';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              queued
                  ? l10n.t('verifyResetRequested')
                  : l10n.t('verifyResetSent'),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        setState(() => _inlineError = l10n.t('verifyResetUnconfirmed'));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _inlineError = AuthErrorMapper.messageFor(e));
      }
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
  }

  void _applyBackendCooldown(Object? isoUntil) {
    var seconds = 60;
    if (isoUntil is String) {
      try {
        final until = DateTime.tryParse(isoUntil);
        if (until != null) {
          final remaining = until.difference(DateTime.now()).inSeconds;
          if (remaining > 0) seconds = remaining.clamp(1, 300);
        }
      } catch (_) {
        // fall through to the default
      }
    }
    _startCooldown(seconds: seconds);
  }

  void _startCooldown({int seconds = 45}) {
    _cooldownTimer?.cancel();
    setState(() => _cooldownSeconds = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds--);
      }
    });
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final deliveryWarning = _deliveryWarning;
    final busy = _isVerifying || _isResending;

    return AuthScaffold(
      maxWidth: 430,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AuthHeader(
            onBack: () => context.go(
              '/forgot-password',
              extra: {'email': widget.initialEmail},
            ),
          ),

          const SizedBox(height: FarmMateMetrics.s7),

          // Heading
          AuthTitle(l10n.t('verifyResetTitle')),

          const SizedBox(height: FarmMateMetrics.s3),

          // Destination description. The identifier (which may be a
          // mobile number) is never shown as an email.
          if (_maskedEmail != null) ...[
            AuthSubtitle(l10n.t('authEnterCodeSentTo')),
            const SizedBox(height: FarmMateMetrics.s1),
            Semantics(
              label: l10n.t('authEmailSemantics', {'email': _maskedEmail}),
              child: Text(
                _maskedEmail!,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ] else
            AuthSubtitle(l10n.t('authEnterCodeRegistered')),

          if (deliveryWarning != null) ...[
            const SizedBox(height: FarmMateMetrics.s3),
            IOSNotice(
              text: deliveryWarning,
              icon: Icons.error_outline_rounded,
              color: colors.critical,
            ),
          ],

          const SizedBox(height: FarmMateMetrics.s7),

          // OTP Input
          AutofillGroup(
            child: Form(key: _formKey, child: _buildOtpInput()),
          ),

          // Inline error
          if (_inlineError != null) ...[
            const SizedBox(height: FarmMateMetrics.s3),
            AuthErrorBanner(message: _inlineError!),
          ],

          const SizedBox(height: FarmMateMetrics.s5),

          // Verify Code button
          AuthPrimaryButton(
            label: l10n.t('authVerifyCode'),
            loadingLabel: l10n.t('authVerifying'),
            isLoading: _isVerifying,
            onPressed: _hasSixDigits ? _handleVerifyOtp : null,
          ),

          const SizedBox(height: FarmMateMetrics.s4),

          // Resend section
          _buildResendSection(),

          const SizedBox(height: FarmMateMetrics.s4),

          // Change Email link
          Center(
            child: TextButton(
              onPressed: busy
                  ? null
                  : () => context.go(
                      '/forgot-password',
                      extra: {'email': widget.initialEmail},
                    ),
              style: TextButton.styleFrom(
                foregroundColor: busy
                    ? colors.textTertiary
                    : colors.primaryAction,
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(l10n.t('verifyResetChangeEmail')),
            ),
          ),

          const SizedBox(height: FarmMateMetrics.s8),
        ],
      ),
    );
  }

  Widget _buildOtpInput() {
    final colors = context.colors;
    final code = _otpController.text;
    final focused = _otpFocusNode.hasFocus;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _otpFocusNode.requestFocus(),
      child: SizedBox(
        height: 56,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Hidden real TextField: captures typing, paste, and OTP autofill.
            // Its own text is invisible; the boxes below render the digits.
            TextField(
              controller: _otpController,
              focusNode: _otpFocusNode,
              enabled: !_isVerifying && !_isResending,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.oneTimeCode],
              autocorrect: false,
              enableSuggestions: false,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              cursorColor: Colors.transparent,
              style: const TextStyle(fontSize: 1, color: Colors.transparent),
              decoration: const InputDecoration(
                filled: false,
                isDense: true,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                counterText: '',
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _handleVerifyOtp(),
            ),
            // Six box visuals driven by the single controller.
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(6, (index) {
                final isActiveBox =
                    focused &&
                    (code.isEmpty ? index == 0 : index == code.length);
                final filled = index < code.length;
                return Expanded(
                  child: Container(
                    height: 56,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isActiveBox || filled
                            ? colors.primaryAction
                            : colors.separator,
                        width: isActiveBox ? 2 : 1,
                      ),
                    ),
                    child: Text(
                      filled ? code[index] : '',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResendSection() {
    final colors = context.colors;
    final l10n = context.l10n;
    final cooldownActive = _cooldownSeconds > 0;
    final waiting = _isResending;

    final label = cooldownActive
        ? l10n.t('authResendIn', {
            'seconds': _cooldownSeconds.toString().padLeft(2, '0'),
          })
        : waiting
        ? l10n.t('verifyResetResending')
        : l10n.t('verifyResetResendOtp');

    return Center(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (cooldownActive) ...[
            Icon(
              Icons.access_time_rounded,
              size: 16,
              color: colors.textSecondary,
            ),
            const SizedBox(width: 6),
          ],
          TextButton(
            onPressed: (cooldownActive || waiting) ? null : _handleResendOtp,
            style: TextButton.styleFrom(
              foregroundColor: colors.primaryAction,
              disabledForegroundColor: colors.textTertiary,
              textStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: AnimatedSwitcher(
              duration: FarmMotion.duration(context),
              switchInCurve: FarmMotion.enter,
              switchOutCurve: FarmMotion.exit.flipped,
              child: Text(
                label,
                key: ValueKey(
                  cooldownActive
                      ? 'countdown'
                      : waiting
                      ? 'resending'
                      : 'resend',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
