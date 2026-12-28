import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import '../../../../shared/widgets/farm_mate_brand_tile.dart';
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
                      fontSize: 12,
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

/// Device-clock greeting, date and time for the Home dashboard.
///
/// The greeting, date and time are computed from [DateTime.now()] in the
/// device's local timezone — never fetched from the backend. A private
/// minute ticker updates the displayed time without rebuilding the rest of
/// the dashboard, and the greeting/date refresh when the app resumes or at
/// midnight.
class LiquidGreeting extends StatefulWidget {
  const LiquidGreeting({super.key, required this.name, this.clock});

  /// The farmer's full name from the dashboard model.
  final String name;

  /// Clock override for tests. Defaults to [DateTime.now].
  final DateTime Function()? clock;

  @override
  State<LiquidGreeting> createState() => _LiquidGreetingState();
}

class _LiquidGreetingState extends State<LiquidGreeting>
    with WidgetsBindingObserver {
  Timer? _minuteTimer;
  DateTime _now = DateTime.now();

  DateTime _readNow() => widget.clock?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _now = _readNow();
    _scheduleMinuteTick();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshNow();
    }
  }

  @override
  void dispose() {
    _minuteTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _refreshNow() {
    final now = _readNow();
    if (!mounted || now == _now) return;
    setState(() => _now = now);
    _scheduleMinuteTick();
  }

  void _scheduleMinuteTick() {
    _minuteTimer?.cancel();
    final now = _readNow();
    // Fire at the start of the next minute so the displayed minute hand
    // stays correct, plus one second so the boundary has passed.
    final nextMinute = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute + 1,
    );
    final delay = nextMinute.difference(now) + const Duration(seconds: 1);
    _minuteTimer = Timer(delay.isNegative ? Duration.zero : delay, _refreshNow);
  }

  String _formatTime(DateTime now) {
    final hour12 = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final minute = now.minute.toString().padLeft(2, '0');
    final period = now.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$minute $period';
  }

  String _formatDate(DateTime now) {
    const weekdays = [
      'Sunday',
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
    ];
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${weekdays[now.weekday % 7]}, ${now.day} ${months[now.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;
    final trimmed = widget.name.trim();
    final displayName = trimmed.isEmpty ? l10n.t('lhFarmerFallback') : trimmed;
    final period = GreetingPeriod.forTime(_now);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Show date/time side-by-side only when there's enough horizontal
        // room. On narrow screens the date is omitted (the time is in the
        // status bar), keeping the header compact and overflow-free.
        final showDateTime =
            constraints.maxWidth.isFinite && constraints.maxWidth > 380;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Left: greeting + farmer name.
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.t(period.localizationKey),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.isDark
                          ? tokens.inkSecondary
                          : const Color(0xFF5A635E),
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      letterSpacing: -0.1,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    displayName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    strutStyle: const StrutStyle(forceStrutHeight: true),
                    style: TextStyle(
                      color: tokens.isDark
                          ? tokens.ink
                          : const Color(0xFF141A17),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
            if (showDateTime) ...[
              const SizedBox(width: 8),
              // Right: date + time, right-aligned.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _formatDate(_now),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.inkTertiary,
                        fontSize: 9,
                        fontWeight: FontWeight.w500,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatTime(_now),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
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
                          ? Colors.black.withValues(alpha: 0.20)
                          : const Color(0x1A2C2410),
                      blurRadius: 16,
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
