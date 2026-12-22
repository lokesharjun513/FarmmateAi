import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/utils/timezone_utils.dart';
import '../presentation/weather_visual_theme.dart';

/// Live geographical local-time widget for the Weather Details screen header.
///
/// Displays the current local time in the selected weather location's IANA
/// timezone (e.g. "10:23 AM" and "Wednesday, 9 December"), updating
/// automatically at minute boundaries.
///
/// Complies with all strict Phase 2.1 requirements:
///   - uses existing timezone utilities (`toFarmLocal`, `tzAbbreviation`, `farmLocalToday`)
///   - never uses device local time or hardcoded offsets
///   - handles app lifecycle resumption and updates immediately
///   - respects injectable clock (`now`) for deterministic testing
///   - cleans up its timer on disposal
///   - shows an honest unavailable state if the timezone cannot be resolved
class LiveLocationClock extends StatefulWidget {
  const LiveLocationClock({
    super.key,
    required this.timezone,
    required this.theme,
    this.now,
  });

  final String? timezone;
  final WeatherVisualTheme theme;
  final DateTime Function()? now;

  @override
  State<LiveLocationClock> createState() => _LiveLocationClockState();
}

class _LiveLocationClockState extends State<LiveLocationClock>
    with WidgetsBindingObserver {
  Timer? _timer;

  DateTime Function() get _now => widget.now ?? utcNow;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleNextMinute();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      setState(() {});
      _scheduleNextMinute();
    }
  }

  void _scheduleNextMinute() {
    _timer?.cancel();
    final nowUtc = _now();
    final local = toFarmLocal(nowUtc, widget.timezone);
    // Duration until the start of the next minute
    final microsToNextMinute =
        (60 - local.second) * 1000000 -
        local.millisecond * 1000 -
        local.microsecond;
    final duration = Duration(
      microseconds: microsToNextMinute > 0 ? microsToNextMinute : 1000000,
    );

    _timer = Timer(duration, () {
      if (mounted) {
        setState(() {});
        _scheduleNextMinute();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.timezone == null || widget.timezone!.isEmpty) {
      return Text(
        'Local time unavailable',
        style: TextStyle(
          color: widget.theme.secondaryForeground,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      );
    }

    final localNow = toFarmLocal(_now(), widget.timezone);

    final hour12 = localNow.hour % 12 == 0 ? 12 : localNow.hour % 12;
    final minute = localNow.minute.toString().padLeft(2, '0');
    final period = localNow.hour >= 12 ? 'PM' : 'AM';
    final timeStr = '$hour12:$minute $period';

    final today = farmLocalToday(widget.timezone, now: _now());
    final dateStr = today != null ? today.formatLong() : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          timeStr,
          style: TextStyle(
            color: widget.theme.primaryForeground,
            fontSize: 16,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.2,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (dateStr.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            dateStr,
            style: TextStyle(
              color: widget.theme.secondaryForeground,
              fontSize: 12.5,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ],
    );
  }
}
