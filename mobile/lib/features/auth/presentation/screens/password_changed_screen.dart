import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../shared/widgets/ios/ios_states.dart';
import '../../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

class PasswordChangedScreen extends StatefulWidget {
  const PasswordChangedScreen({super.key, this.email = ''});

  final String email;

  @override
  State<PasswordChangedScreen> createState() => _PasswordChangedScreenState();
}

class _PasswordChangedScreenState extends State<PasswordChangedScreen> {
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_reduceMotion) {
        // Animation started via didChangeDependencies
      }
    });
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

  @override
  void dispose() {
    super.dispose();
  }

  // ─── Build ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final colors = context.colors;
    final l10n = context.l10n;

    // Clear sensitive recovery state
    // OTP and reset authorization are kept in memory only
    // and will be cleared when navigating away

    return AuthScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: FarmMateMetrics.s6),

          const AuthHeader(showBack: false),
          const SizedBox(height: FarmMateMetrics.s4),
          // ── Success mark ──
          Center(
            child: Container(
              width: 92,
              height: 92,
              decoration: BoxDecoration(
                color: colors.green.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check_rounded, size: 48, color: colors.green),
            ),
          ),

          const SizedBox(height: FarmMateMetrics.s6),

          // ── Password Changed! heading ──
          Center(
            child: AuthTitle(l10n.t('passwordChangedTitle'), center: true),
          ),

          const SizedBox(height: FarmMateMetrics.s2),

          // ── Confirmation message ──
          Center(
            child: AuthSubtitle(
              l10n.t('passwordChangedMessage'),
              center: true,
              maxWidth: 300,
            ),
          ),

          const SizedBox(height: FarmMateMetrics.s5),

          // ── Email notification message ──
          // Note: Actual delivery status may vary; we describe it as queued
          // to be accurate about what the backend actually guarantees.
          IOSNotice(
            text: l10n.t('passwordChangedNotice'),
            icon: Icons.mark_email_read_outlined,
            color: colors.blue,
          ),

          const SizedBox(height: FarmMateMetrics.s7),

          // ── Back to Sign In button ──
          AuthPrimaryButton(
            label: l10n.t('passwordChangedBack'),
            loadingLabel: l10n.t('authSigningIn'),
            isLoading: authProvider.isLoading,
            onPressed: () {
              // Clear sensitive recovery state and navigate to login
              // Do not automatically authenticate the user
              context.go('/login');
            },
          ),

          const SizedBox(height: FarmMateMetrics.s6),

          // ── Brand chips ──
          const Center(child: BrandChips()),

          const SizedBox(height: FarmMateMetrics.s7),
        ],
      ),
    );
  }
}
