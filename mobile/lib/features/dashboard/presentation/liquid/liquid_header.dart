import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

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
            const FarmMateBrandTile(size: 46),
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
                      color: const Color(0xFF14271E),
                      fontSize: 19,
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
                      color: const Color(0xFF52665E),
                      fontSize: 12.5,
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

  @override
  Widget build(BuildContext context) {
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
            constraints.maxWidth.isFinite && constraints.maxWidth > 340;
        final locale = Localizations.localeOf(context).toString();
        final date = DateFormat('EEEE, d MMMM', locale).format(_now);
        final time = MediaQuery.alwaysUse24HourFormatOf(context)
            ? DateFormat.Hm(locale).format(_now)
            : DateFormat.jm(locale).format(_now);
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
                      color: const Color(0xFF455C52),
                      fontSize: 13.5,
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
                      color: const Color(0xFF14271E),
                      fontSize: constraints.maxWidth < 390 ? 21 : 24,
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
                constraints: const BoxConstraints(maxWidth: 116),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      date,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xFF52665E),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      time,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xFF14271E),
                        fontSize: 18,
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

  static const Color _goldenHighlight = Color(0xFFEAC66F);
  static const Color _goldenLower = Color(0xFFC79231);
  static const Color _amberGlow = Color(0xFFB88724);
  static const Color _darkShadow = Color(0xFF80601F);
  static const Color _bellInk = Color(0xFF684610);

  @override
  Widget build(BuildContext context) {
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
        child: SizedBox(
          width: 48,
          height: 48,
          child: PressScale(
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                // Outer soft neumorphic shadow (drawn outside the circle clip).
                Container(
                  key: const Key('home_notification_surface'),
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [_goldenHighlight, _goldenLower],
                    ),
                    border: Border.all(
                      color: const Color(0xFFBE913B),
                      width: 0.8,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _amberGlow.withValues(alpha: 0.80),
                        blurRadius: 4,
                        spreadRadius: 0,
                        offset: Offset.zero,
                      ),
                      BoxShadow(
                        color: _darkShadow.withValues(alpha: 0.22),
                        blurRadius: 8,
                        spreadRadius: 0,
                        offset: const Offset(3, 5),
                      ),
                    ],
                  ),
                  child: Material(
                    color: Colors.transparent,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: Ink(
                      decoration: BoxDecoration(shape: BoxShape.circle),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: handleTap,
                        child: const CustomPaint(
                          foregroundPainter: _BellNeumorphicPainter(),
                          child: SizedBox(
                            width: 46,
                            height: 46,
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
                          color: _darkShadow,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _goldenHighlight,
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
      ),
    );
  }
}

/// Subtle upper-left golden highlight and restrained inner lower-right shade.
class _BellNeumorphicPainter extends CustomPainter {
  const _BellNeumorphicPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final oval = (Offset.zero & size).deflate(1);

    canvas.save();
    canvas.clipPath(Path()..addOval(Offset.zero & size));

    final highlight = Paint()
      ..color = const Color(0x66FFE2A0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);

    canvas.save();
    canvas.translate(-1.5, -1.5);
    canvas.drawOval(oval, highlight);
    canvas.restore();

    final innerShadow = Paint()
      ..color = const Color(0x33A66F12)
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
          width: 46,
          height: 46,
          padding: EdgeInsets.zero,
          borderRadius: BorderRadius.circular(DashboardMetrics.pillRadius),
          fill: const Color(0xD9F2F6F3),
          borderColor: const Color(0x66809188),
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
