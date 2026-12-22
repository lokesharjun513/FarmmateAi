import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../data/auth_error_mapper.dart';
import '../../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialIdentifier = ''});

  final String initialIdentifier;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _identifierController =
      TextEditingController(text: widget.initialIdentifier);
  bool _isSubmitting = false;

  @override
  void dispose() {
    _identifierController.dispose();
    super.dispose();
  }

  Future<void> _handleSendOtp() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSubmitting = true;
    });

    FocusScope.of(context).unfocus();
    final authProvider = context.read<AuthProvider>();
    final l10n = context.l10n;

    try {
      final result = await authProvider.forgotPassword(
        identifier: _identifierController.text.trim(),
      );

      if (!mounted) return;

      final data = result['data'];
      final status = data is Map ? data['status'] : result['status'];
      final detail = result['detail'];

      if (status == 'cooldown') {
        _showCooldownDialog(
          data is Map ? data.cast<String, dynamic>() : result,
        );
      } else if (status == 'error' || detail != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AuthErrorMapper.messageForResult(
                result,
                unknownMessage: l10n.t('forgotUnknownError'),
              ),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        final identifier = _identifierController.text.trim();
        context.go(
          '/verify-otp',
          extra: {
            'identifier': identifier,
            'email': identifier,
            'resend_cooldown_until': data is Map
                ? data['resend_cooldown_until']
                : null,
            'delivery_status': data is Map ? data['delivery_status'] : null,
          },
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AuthErrorMapper.messageFor(
              e,
              unknownMessage: l10n.t('forgotUnknownError'),
            ),
          ),
          behavior: SnackBarBehavior.floating,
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

  void _showCooldownDialog(Map<String, dynamic> result) {
    final l10n = context.l10n;
    final cooldownUntil = result['resend_cooldown_until'];

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(l10n.t('forgotCooldownTitle')),
        content: Text(
          cooldownUntil != null
              ? l10n.t('forgotCooldownBody', {
                  'time': _formatCooldownTime(cooldownUntil),
                })
              : l10n.t('forgotCooldownBodyGeneric'),
        ),
        actions: [
          TextButton(
            onPressed: () => context.pop(),
            child: Text(l10n.t('authOk')),
          ),
        ],
      ),
    );
  }

  String _formatCooldownTime(String? isoString) {
    final l10n = context.l10n;

    if (isoString == null) return l10n.t('forgotShortTime');

    try {
      final expiry = DateTime.parse(isoString);
      final difference = expiry.difference(DateTime.now()).inSeconds;
      if (difference <= 0) return l10n.t('forgotNow');
      final minutes = (difference / 60).ceil();
      return minutes > 1
          ? l10n.t('forgotMinuteMany', {'count': minutes})
          : l10n.t('forgotMinuteOne', {'count': minutes});
    } catch (_) {
      return l10n.t('forgotShortTime');
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final isLoading = _isSubmitting || authProvider.isLoading;
    final colors = context.colors;
    final l10n = context.l10n;

    return AuthScaffold(
      maxWidth: 430,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AuthHeader(onBack: () => context.go('/login')),

          const SizedBox(height: FarmMateMetrics.s7),

          // Heading
          AuthTitle(l10n.t('forgotTitle')),

          const SizedBox(height: FarmMateMetrics.s2),

          // Description
          AuthSubtitle(l10n.t('forgotDescription'), maxWidth: 340),

          const SizedBox(height: FarmMateMetrics.s7),

          // Email / mobile input
          AuthCard(
            child: AutofillGroup(
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _identifierController,
                      enabled: !isLoading,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.send,
                      autofillHints: const [
                        AutofillHints.email,
                        AutofillHints.telephoneNumber,
                      ],
                      textCapitalization: TextCapitalization.none,
                      autocorrect: false,
                      enableSuggestions: false,
                      maxLength: 255,
                      onChanged: (_) => authProvider.clearError(),
                      style: TextStyle(color: colors.textPrimary, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: l10n.t('authEmailOrMobile'),
                        prefixIcon: const Icon(Icons.email_outlined),
                        counterText: '',
                        fillColor: colors.surfaceSecondary,
                      ),
                      validator: (value) {
                        final identifier = value?.trim() ?? '';
                        if (identifier.isEmpty) {
                          return l10n.t('authIdentifierEmpty');
                        }
                        final isEmail = RegExp(
                          r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                        ).hasMatch(identifier);
                        final isMobile = RegExp(
                          r'^\d{10}$',
                        ).hasMatch(identifier);
                        if (!isEmail && !isMobile) {
                          return l10n.t('authIdentifierInvalid');
                        }
                        return null;
                      },
                      onFieldSubmitted: (_) {
                        if (!isLoading) _handleSendOtp();
                      },
                    ),

                    const SizedBox(height: FarmMateMetrics.s6),

                    AuthPrimaryButton(
                      label: l10n.t('authSendOtp'),
                      loadingLabel: l10n.t('forgotSending'),
                      isLoading: isLoading,
                      onPressed: _handleSendOtp,
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: FarmMateMetrics.s6),

          // Footer
          Center(
            child: TextButton(
              onPressed: isLoading ? null : () => context.go('/login'),
              style: TextButton.styleFrom(
                foregroundColor: colors.primaryAction,
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(l10n.t('forgotBackToSignIn')),
            ),
          ),

          const SizedBox(height: FarmMateMetrics.s8),
        ],
      ),
    );
  }
}
