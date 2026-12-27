import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farm_motion.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../auth/providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

/// Brand introduction with no artificial loading delay. The Android 12+
/// splash already displays the launcher icon; this screen continues that
/// mark with one restrained entrance and leaves as soon as auth is ready.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.onEntranceComplete});

  final VoidCallback? onEntranceComplete;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance;
  late final Animation<double> _markScale;
  late final Animation<double> _copyFade;
  bool _routed = false;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(vsync: this, duration: FarmMotion.standard);
    final curve = CurvedAnimation(parent: _entrance, curve: FarmMotion.enter);
    _markScale = Tween<double>(begin: 0.94, end: 1).animate(curve);
    _copyFade = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(
        parent: _entrance,
        curve: const Interval(0.25, 1, curve: FarmMotion.enter),
      ),
    );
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

  String _status(AuthProvider auth) => auth.isAuthenticated
      ? context.l10n.t('splashWelcomeBack')
      : context.l10n.t('splashPreparing');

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
    final colors = context.colors;
    final l10n = context.l10n;
    final footer = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: FarmMateMetrics.s5,
        vertical: 12,
      ),
      child: Text(
        l10n.t('splashBrandValues'),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: colors.textTertiary.withValues(alpha: 0.9),
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 1,
        ),
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: FarmMateTheme.systemBars(Theme.of(context).brightness),
      child: Scaffold(
        backgroundColor: colors.systemBackground,
        body: Stack(
          children: [
            const _SplashBackground(),
            SafeArea(
              child: Column(
                children: [
                  // Balance the measured footer so it cannot shift the centre.
                  Visibility(
                    visible: false,
                    maintainState: true,
                    maintainAnimation: true,
                    maintainSize: true,
                    child: footer,
                  ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: FarmMateMetrics.s7,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ScaleTransition(
                              scale: _markScale,
                              child: const _SplashBrand(),
                            ),
                            FadeTransition(
                              opacity: _copyFade,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox(height: 28),
                                  Text(
                                    'FarmMate AI',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .displaySmall
                                        ?.copyWith(
                                          color: colors.textPrimary,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -1,
                                        ),
                                  ),
                                  const SizedBox(height: 8),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 280,
                                    ),
                                    child: Text(
                                      l10n.t('splashTagline'),
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyLarge
                                          ?.copyWith(
                                            color: colors.textSecondary,
                                            height: 1.45,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(height: 36),
                                  AnimatedSwitcher(
                                    duration:
                                        MediaQuery.disableAnimationsOf(context)
                                        ? Duration.zero
                                        : FarmMotion.standard,
                                    switchInCurve: FarmMotion.enter,
                                    switchOutCurve: FarmMotion.exit,
                                    child: Semantics(
                                      key: ValueKey(_status(auth)),
                                      liveRegion: true,
                                      child: Text(
                                        _status(auth),
                                        textAlign: TextAlign.center,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: colors.textTertiary,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w500,
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  footer,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Concentric rings around the unchanged official brand tile.
class _SplashBrand extends StatelessWidget {
  const _SplashBrand();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 148,
          height: 148,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.primaryAction.withValues(alpha: 0.06),
          ),
        ),
        Container(
          width: 118,
          height: 118,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: colors.primaryAction.withValues(alpha: 0.16),
            ),
          ),
        ),
        const AuthBrandMark(size: 88),
      ],
    );
  }
}

class _SplashBackground extends StatelessWidget {
  const _SplashBackground();

  @override
  Widget build(BuildContext context) {
    final primary = context.colors.primaryAction;
    final dark = context.colors.isDark;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          children: [
            Positioned(
              top: -170,
              right: -145,
              child: _SplashOrb(
                size: 350,
                color: primary.withValues(alpha: dark ? 0.12 : 0.07),
              ),
            ),
            Positioned(
              bottom: -210,
              left: -165,
              child: _SplashOrb(
                size: 390,
                color: primary.withValues(alpha: dark ? 0.10 : 0.05),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SplashOrb extends StatelessWidget {
  const _SplashOrb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    );
  }
}
