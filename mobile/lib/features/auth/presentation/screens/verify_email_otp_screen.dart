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

/// Verify email OTP screen for the registration flow.
///
/// After a user registers, their account is inactive until they verify
/// their email address by entering the 6-digit OTP sent to their email.
/// This screen handles OTP input, verification, resend, and the option
/// to change the email address or restart registration.
class VerifyEmailOtpScreen extends StatefulWidget {
  const VerifyEmailOtpScreen({
    super.key,
    required this.initialEmail,
    this.maskedEmail,
    this.deliveryStatus,
    this.initialCodeSent = true,
  });

  final String initialEmail;
  final String? maskedEmail;
  final String? deliveryStatus;
  final bool initialCodeSent;

  @override
  State<VerifyEmailOtpScreen> createState() => _VerifyEmailOtpScreenState();
}

class _VerifyEmailOtpScreenState extends State<VerifyEmailOtpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _otpController = TextEditingController();
  final _otpFocusNode = FocusNode();

  bool _isVerifying = false;
  bool _isResending = false;
  bool _codeSent = true;
  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    _codeSent = widget.initialCodeSent;
    _otpController.addListener(_onCodeChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _otpFocusNode.requestFocus();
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

  bool get _hasSixDigits => _otpController.text.length == 6;

  String? get _deliveryWarning {
    final l10n = context.l10n;

    switch (widget.deliveryStatus) {
      case 'failed':
        return l10n.t('verifyEmailDeliveryFailed');
      case 'disabled':
        return l10n.t('authDeliveryDisabled');
      default:
        return null;
    }
  }

  void _backToLogin() {
    final authProvider = context.read<AuthProvider>();
    authProvider.clearError();
    authProvider.clearRegistrationDraft();
    context.go('/login');
  }

  void _onCodeChanged() {
    if (!mounted) return;
    setState(() {
      _inlineError = null;
    });
  }

  Future<void> _handleVerifyOtp() async {
    if (_isVerifying || !_hasSixDigits) return;

    setState(() {
      _isVerifying = true;
      _inlineError = null;
    });

    final authProvider = context.read<AuthProvider>();

    try {
      final result = await authProvider.verifyEmailOtp(
        email: widget.initialEmail,
        otp: _otpController.text,
      );

      if (!mounted) return;

      if (result['success'] == true && authProvider.isAuthenticated) {
        context.go(
          authProvider.hasFarmerProfile ? '/dashboard' : '/onboarding',
        );
      } else {
        final msg = AuthErrorMapper.messageForResult(result);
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

  Future<void> _handleResendOtp() async {
    if (_isResending || _cooldownSeconds > 0) return;

    setState(() {
      _isResending = true;
      _inlineError = null;
    });

    final authProvider = context.read<AuthProvider>();
    final l10n = context.l10n;

    try {
      final result = await authProvider.resendEmailOtp(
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.t('authWaitBeforeResend')),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else if (status == 'error' || result['detail'] != null) {
        setState(() => _inlineError = AuthErrorMapper.messageForResult(result));
      } else if (deliveryStatus == 'failed') {
        setState(() => _inlineError = l10n.t('verifyEmailDeliveryFailed'));
      } else if (deliveryStatus == 'disabled') {
        setState(() => _inlineError = l10n.t('authDeliveryDisabled'));
      } else if (deliveryStatus == 'accepted' || deliveryStatus == 'queued') {
        _otpController.clear();
        _codeSent = true;
        _inlineError = null;
        _startCooldown(seconds: 60);
        final destination = _maskedEmail;
        final queued = deliveryStatus == 'queued';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              queued
                  ? (destination != null
                        ? l10n.t('verifyEmailCodeRequestedTo', {
                            'destination': destination,
                          })
                        : l10n.t('verifyEmailCodeRequestedRegistered'))
                  : (destination != null
                        ? l10n.t('verifyEmailCodeSentTo', {
                            'destination': destination,
                          })
                        : l10n.t('verifyEmailCodeSentRegistered')),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        // Backend response did not confirm provider acceptance.
        setState(() => _inlineError = l10n.t('verifyEmailDeliveryUnconfirmed'));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _inlineError = AuthErrorMapper.messageFor(e));
      }
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
  }

  void _startCooldown({int seconds = 60}) {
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
          AuthHeader(onBack: _backToLogin),

          const SizedBox(height: FarmMateMetrics.s7),

          // Heading
          AuthTitle(l10n.t('verifyEmailTitle')),

          const SizedBox(height: FarmMateMetrics.s3),

          // Email description. The login identifier (which may be a
          // mobile number) is never shown as a destination.
          if (_maskedEmail != null) ...[
            AuthSubtitle(
              _codeSent
                  ? l10n.t('authEnterCodeSentTo')
                  : l10n.t('verifyEmailNotVerifiedTo'),
            ),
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
            AuthSubtitle(
              _codeSent
                  ? l10n.t('authEnterCodeRegistered')
                  : l10n.t('verifyEmailNotVerifiedRegistered'),
            ),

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

          // Account already exists after submission; never allow an
          // unauthenticated email change from this screen.
          Center(
            child: TextButton(
              onPressed: busy ? null : _backToLogin,
              style: TextButton.styleFrom(
                foregroundColor: busy
                    ? colors.textTertiary
                    : colors.primaryAction,
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(l10n.t('authBackToLogin')),
            ),
          ),

          const SizedBox(height: FarmMateMetrics.s8),
        ],
      ),
    );
  }

  /// Server-authoritative masked email for display.
  ///
  /// When a masked email is passed from the server (e.g. login via mobile
  /// number), it is used verbatim. The server has resolved the account's
  /// registered email so a mobile identifier is never displayed as the
  /// delivery destination.
  ///
  /// When no masked_email is provided (e.g. registration flow or pre-server
  /// response), returns null so the screen falls back to a generic
  /// destination message rather than fabricating an address.
  String? get _maskedEmail {
    final value = widget.maskedEmail?.trim();
    if (value == null || value.isEmpty) {
      return null;
    }
    // Only accept an actual email-shaped server mask. Never render a mobile
    // number or any identifier without an email domain as a destination.
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)) {
      return null;
    }
    return value;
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
        ? l10n.t('verifyEmailSending')
        : _codeSent
        ? l10n.t('authResendCode')
        : l10n.t('authSendCode');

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
