import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import '../widgets/dashboard_icons.dart';
import 'glass_container.dart';
import 'greeting_period.dart';
import 'press_scale.dart';

/// Liquid Glass header for the Home dashboard.
///
/// The brand row: paddy logo tile, app name, tagline, notification button and
/// profile avatar. The greeting is a separate [LiquidGreeting] so the screen
/// can place it independently. Every visible value comes from the caller;
/// nothing here invents a name, count or status.
class LiquidHeader extends StatelessWidget {
  const LiquidHeader({
    super.key,
    required this.farmerName,
    required this.initials,
    required this.unreadCount,
    required this.onProfile,
    required this.onNotifications,
  });

  final String farmerName;
  final String initials;
  final int unreadCount;
  final VoidCallback onProfile;
  final VoidCallback onNotifications;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;

    final trimmedInitials = initials.trim();
    final name = farmerName.trim();
    final fallbackInitials = name.isEmpty
        ? ''
        : name.substring(0, 1).toUpperCase();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const FarmMateBrandTile(),
            const SizedBox(width: DashboardMetrics.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.t('appName'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.t('lhTagline'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.inkSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: DashboardMetrics.s2),
            _NotificationButton(
              key: const Key('home_notification_button'),
              unreadCount: unreadCount,
              onTap: onNotifications,
            ),
            const SizedBox(width: DashboardMetrics.s2),
            _ProfileButton(
              key: const Key('home_profile_button'),
              initials: trimmedInitials.isNotEmpty
                  ? trimmedInitials
                  : fallbackInitials,
              onTap: onProfile,
            ),
          ],
        ),
      ],
    );
  }
}

/// Time-of-day greeting over the farmer's name.
///
/// The greeting follows the device's local clock ([GreetingPeriod]) and
/// refreshes when the app resumes or when the period rolls over while the
/// dashboard stays open. Empty names fall back to a localized "Farmer";
/// long names stop at two lines with an ellipsis.
class LiquidGreeting extends StatefulWidget {
  const LiquidGreeting({
    super.key,
    required this.name,
    this.dateLabel,
    this.clock,
  });

  final String name;
  final String? dateLabel;

  /// Optional clock override for tests. Defaults to [DateTime.now].
  final DateTime Function()? clock;

  @override
  State<LiquidGreeting> createState() => _LiquidGreetingState();
}

class _LiquidGreetingState extends State<LiquidGreeting>
    with WidgetsBindingObserver {
  Timer? _periodTimer;
  late GreetingPeriod _period;

  DateTime _now() => widget.clock?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _period = GreetingPeriod.forTime(_now());
    _schedulePeriodRefresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPeriod();
    }
  }

  void _refreshPeriod() {
    final period = GreetingPeriod.forTime(_now());
    if (period != _period && mounted) {
      setState(() => _period = period);
    }
    _schedulePeriodRefresh();
  }

  void _schedulePeriodRefresh() {
    _periodTimer?.cancel();
    final now = _now();
    final next = GreetingPeriod.nextChangeAfter(now);
    // One extra second so the boundary has definitely passed when it fires.
    final delay = next.difference(now) + const Duration(seconds: 1);
    _periodTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      _refreshPeriod,
    );
  }

  @override
  void dispose() {
    _periodTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;
    final trimmed = widget.name.trim();
    final displayName = trimmed.isEmpty ? l10n.t('lhFarmerFallback') : trimmed;
    final dateLabel = widget.dateLabel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if ((dateLabel ?? '').isNotEmpty) ...[
          Text(
            dateLabel!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DashboardType.caption(tokens.inkTertiary),
          ),
          const SizedBox(height: 6),
        ],
        Text(
          l10n.t(_period.localizationKey),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: tokens.isDark
                ? tokens.inkSecondary
                : const Color(0xFF5A635E),
            fontSize: 15,
            fontWeight: FontWeight.w400,
            letterSpacing: -0.1,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          displayName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: tokens.isDark ? tokens.ink : const Color(0xFF141A17),
            fontSize: 28,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
            height: 1.15,
          ),
        ),
      ],
    );
  }
}

class FarmMateBrandTile extends StatelessWidget {
  const FarmMateBrandTile({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tokens.paddyGradientStart, tokens.paddyGradientEnd],
        ),
        boxShadow: [
          BoxShadow(
            color: tokens.paddy.withValues(alpha: 0.28),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: const Center(
        child: DashboardGlyph(
          DashboardIconRole.brandLogo,
          color: Colors.white,
          size: 24,
        ),
      ),
    );
  }
}

class _NotificationButton extends StatelessWidget {
  const _NotificationButton({
    super.key,
    required this.unreadCount,
    required this.onTap,
  });

  final int unreadCount;
  final VoidCallback onTap;

  // Golden neumorphic palette from the 2026 header brief.
  static const Color _lightYellow = Color(0xFFFFF5BD);
  static const Color _goldenYellow = Color(0xFFFFD65A);
  static const Color _darkGolden = Color(0xFFE4A31B);
  static const Color _bellInk = Color(0xFF704306);

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;
    final hasUnread = unreadCount > 0;

    void handleTap() {
      HapticFeedback.selectionClick();
      onTap();
    }

    return Semantics(
      button: true,
      label: hasUnread
          ? l10n.t('lhUnreadNotifications', {'count': unreadCount})
          : l10n.t('lhNotifications'),
      onTap: handleTap,
      child: ExcludeSemantics(
        child: PressScale(
          pressedScale: 0.94,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Outer soft neumorphic shadow (drawn outside the circle clip).
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: tokens.isDark
                          ? Colors.black.withValues(alpha: 0.50)
                          : const Color(0x332C2410),
                      blurRadius: 12,
                      offset: const Offset(0, 5),
                    ),
                    BoxShadow(
                      color: Colors.white.withValues(
                        alpha: tokens.isDark ? 0.06 : 0.70,
                      ),
                      blurRadius: 2,
                      offset: const Offset(-1, -1),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: Ink(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [_lightYellow, _goldenYellow, _darkGolden],
                        stops: [0.0, 0.55, 1.0],
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(
                          alpha: tokens.isDark ? 0.30 : 0.60,
                        ),
                        width: 0.8,
                      ),
                    ),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: handleTap,
                      child: const CustomPaint(
                        foregroundPainter: _BellNeumorphicPainter(),
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Center(
                            child: DashboardGlyph(
                              DashboardIconRole.notification,
                              color: _bellInk,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (hasUnread)
                Positioned(
                  top: 8,
                  right: 9,
                  child: IgnorePointer(
                    child: Container(
                      key: const Key('home_notification_badge'),
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: tokens.turmeric,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: tokens.isDark
                              ? tokens.background
                              : Colors.white,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Neumorphic inner shading for the bell: warm-white highlight along the
/// upper-left edge and a very light golden inner shadow along the lower-right.
class _BellNeumorphicPainter extends CustomPainter {
  const _BellNeumorphicPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final oval = (Offset.zero & size).deflate(1);

    canvas.save();
    canvas.clipPath(Path()..addOval(Offset.zero & size));

    final highlight = Paint()
      ..color = const Color(0x99FFFDF2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);

    canvas.save();
    canvas.translate(-1.5, -1.5);
    canvas.drawOval(oval, highlight);
    canvas.restore();

    final innerShadow = Paint()
      ..color = const Color(0x33B07E12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    canvas.save();
    canvas.translate(1.5, 1.5);
    canvas.drawOval(oval, innerShadow);
    canvas.restore();

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BellNeumorphicPainter oldDelegate) => false;
}

class _ProfileButton extends StatelessWidget {
  const _ProfileButton({
    super.key,
    required this.initials,
    required this.onTap,
  });

  final String initials;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;
    final trimmed = initials.trim();

    void handleTap() {
      HapticFeedback.selectionClick();
      onTap();
    }

    return Semantics(
      button: true,
      label: l10n.t('lhOpenProfile'),
      onTap: handleTap,
      child: ExcludeSemantics(
        child: GlassContainer(
          width: 44,
          height: 44,
          padding: EdgeInsets.zero,
          borderRadius: BorderRadius.circular(DashboardMetrics.pillRadius),
          shadows: false,
          onTap: handleTap,
          child: Center(
            child: trimmed.isEmpty
                ? DashboardGlyph(
                    DashboardIconRole.profile,
                    color: tokens.inkSecondary,
                    size: 22,
                  )
                : Text(
                    trimmed,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: tokens.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
