import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

class ConfirmEmailScreen extends StatefulWidget {
  const ConfirmEmailScreen({super.key});

  @override
  State<ConfirmEmailScreen> createState() => _ConfirmEmailScreenState();
}

class _ConfirmEmailScreenState extends State<ConfirmEmailScreen> {
  bool _isSending = false;

  Future<void> _sendOtp() async {
    if (_isSending) return;

    final provider = context.read<AuthProvider>();
    final draft = provider.registrationDraft;
    if (draft == null) return;

    setState(() => _isSending = true);

    try {
      final success = await provider.register(
        fullName: draft.fullName,
        mobile: draft.mobile,
        email: draft.email,
        password: draft.password,
      );

      if (!mounted) return;

      if (!success) {
        return;
      }

      final displayEmail =
          provider.registrationMaskedEmail?.trim().isNotEmpty == true
          ? provider.registrationMaskedEmail
          : draft.email;

      context.go(
        '/verify-email-otp',
        extra: {
          'login_identifier': draft.email,
          'masked_email': displayEmail,
          'delivery_status': provider.registrationDeliveryStatus,
          'code_sent': true,
        },
      );
    } catch (_) {
      if (!mounted) return;
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  void _changeEmail() {
    final provider = context.read<AuthProvider>();
    provider.requestRegistrationEmailEdit();
    context.go('/register');
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AuthProvider>();
    final draft = provider.registrationDraft;
    final isLoading = _isSending || provider.isLoading;
    final colors = context.colors;
    final l10n = context.l10n;

    if (draft == null) {
      return AuthScaffold(
        maxWidth: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AuthHeader(onBack: () => context.go('/register')),
            const SizedBox(height: FarmMateMetrics.s6),
            AuthTitle(l10n.t('confirmEmailTitle')),
            const SizedBox(height: FarmMateMetrics.s3),
            AuthSubtitle(l10n.t('confirmEmailMissingDraft')),
            const SizedBox(height: FarmMateMetrics.s6),
            AuthCard(
              child: AuthPrimaryButton(
                label: l10n.t('confirmEmailBackToRegistration'),
                loadingLabel: l10n.t('authPleaseWait'),
                isLoading: false,
                onPressed: () => context.go('/register'),
              ),
            ),
          ],
        ),
      );
    }

    return AuthScaffold(
      maxWidth: 460,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AuthHeader(onBack: isLoading ? null : _changeEmail),
          const SizedBox(height: FarmMateMetrics.s6),
          AuthTitle(l10n.t('confirmEmailTitle')),
          const SizedBox(height: 8),
          AuthSubtitle(l10n.t('confirmEmailDescription')),
          const SizedBox(height: FarmMateMetrics.s6),
          AuthCard(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (provider.errorMessage != null) ...[
                  AuthErrorBanner(
                    message: provider.errorMessage!,
                    semanticPrefix: l10n.t('confirmEmailErrorSemantics'),
                  ),
                  const SizedBox(height: 16),
                ],
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: colors.primaryAction.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.email_outlined,
                        color: colors.primaryAction,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: FarmMateMetrics.s3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.t('authEmailAddress'),
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Semantics(
                            label: l10n.t('authEmailSemantics', {
                              'email': draft.email,
                            }),
                            child: Text(
                              draft.email,
                              key: const Key('confirm_email_address'),
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                AuthPrimaryButton(
                  label: l10n.t('authSendOtp'),
                  loadingLabel: l10n.t('confirmEmailSendingOtp'),
                  isLoading: isLoading,
                  onPressed: _sendOtp,
                ),
                const SizedBox(height: FarmMateMetrics.s2),
                TextButton(
                  onPressed: isLoading ? null : _changeEmail,
                  style: TextButton.styleFrom(
                    foregroundColor: colors.primaryAction,
                  ),
                  child: Text(l10n.t('confirmEmailChange')),
                ),
              ],
            ),
          ),
          const SizedBox(height: FarmMateMetrics.s5),
          Center(
            child: Text(
              l10n.t('confirmEmailNoCode'),
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
          ),
          const SizedBox(height: FarmMateMetrics.s7),
        ],
      ),
    );
  }
}
