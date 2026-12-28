import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/farm_motion.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../../core/connectivity/connection_experience_controller.dart';
import '../../../../shared/widgets/farm_mate_brand_tile.dart';
import '../../../../shared/widgets/farmmate_journey_painting.dart';

/// Premium startup animation screen.
///
/// Displays the FarmMate AI logo and application name above a responsive,
/// centered farmer journey animation. A subtle loading indicator and
/// contextual status message appear below the animation. All system bars
/// match the light agricultural theme. The screen fades in on entrance and
/// navigates away as soon as authentication state settles.
///
/// Backend readiness is observed through [ConnectionExperienceController];
/// while the backend is waking up, the journey animation plays and the status
/// message updates with elapsed time. When the backend becomes ready, the
/// screen navigates to the appropriate application screen.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.onEntranceComplete});

  final VoidCallback? onEntranceComplete;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance;
  bool _routed = false;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(vsync: this, duration: FarmMotion.standard);
    _entrance.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onEntranceComplete?.call();
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1;
    } else if (_entrance.isDismissed) {
      _entrance.forward();
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  void _navigateToNext(Duration _) {
    if (!mounted || _routed || ModalRoute.isCurrentOf(context) != true) return;
    final auth = context.read<AuthProvider>();
    if (auth.isInitial || auth.isLoading) return;
    _routed = true;
    if (auth.isAuthenticated) {
      context.go(auth.hasFarmerProfile ? '/dashboard' : '/onboarding');
    } else {
      context.go('/login');
    }
  }

  String _statusMessage(
    BuildContext context,
    AuthProvider auth,
    ConnectionExperienceController? experience,
  ) {
    final l10n = context.l10n;
    final state = experience?.state;
    final elapsed = experience?.elapsed ?? Duration.zero;

    switch (state) {
      case ConnectionExperienceState.internetUnavailable:
        return l10n.t('connOfflineStatus');
      case ConnectionExperienceState.extendedServerFailure:
        return l10n.t('connStatusExtended');
      case ConnectionExperienceState.backendReady:
        return auth.isAuthenticated
            ? l10n.t('splashWelcomeBack')
            : l10n.t('splashPreparing');
      case ConnectionExperienceState.checkingConnection:
      case ConnectionExperienceState.connectingToServer:
      case ConnectionExperienceState.waitingForBackendReadiness:
        break;
      case null:
        break;
    }

    final seconds = elapsed.inSeconds;
    if (seconds < 5) return l10n.t('connStatus0');
    if (seconds < 15) return l10n.t('connStatus1');
    if (seconds < 30) return l10n.t('connStatus2');
    if (seconds < 60) return l10n.t('connStatus3');
    if (seconds < 120) return l10n.t('connStatus4');
    return l10n.t('connStatusExtended');
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (_entrance.isCompleted &&
        !auth.isInitial &&
        !auth.isLoading &&
        ModalRoute.isCurrentOf(context) == true &&
        !_routed) {
      WidgetsBinding.instance.addPostFrameCallback(_navigateToNext);
    }

    ConnectionExperienceController? experience;
    try {
      experience = Provider.of<ConnectionExperienceController>(
        context,
        listen: false,
      );
    } catch (_) {
      experience = null;
    }
    final statusMessage = _statusMessage(context, auth, experience);
    final isWaiting =
        experience != null &&
        (experience.state == ConnectionExperienceState.checkingConnection ||
            experience.state == ConnectionExperienceState.connectingToServer ||
            experience.state ==
                ConnectionExperienceState.waitingForBackendReadiness);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: FarmMateTheme.systemBars(Brightness.light),
      child: Scaffold(
        backgroundColor: AppColors.startupBgPrimary,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Brand: logo + application name.
                  Column(
                    children: [
                      const FarmMateBrandTile(size: 56),
                      const SizedBox(height: FarmMateMetrics.s2),
                      Text(
                        'FarmMate AI',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.startupTextPrimary,
                          fontSize: 23,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.4,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 38),

                  // Responsive farmer journey animation, centred
                  // horizontally, scaled to available space.
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: 420,
                      maxHeight: 320,
                    ),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: FarmMateJourneyPainting(
                        maxWidth: 420,
                        maxHeight: 320,
                      ),
                    ),
                  ),

                  const SizedBox(height: FarmMateMetrics.s4),

                  // Loading indicator + contextual status message.
                  if (isWaiting) ...[
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.startupBrandGreen,
                      ),
                    ),
                    const SizedBox(height: FarmMateMetrics.s2),
                  ],
                  Text(
                    statusMessage,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.startupTextSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                    ),
                  ),

                  const SizedBox(height: 38),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
