import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../core/utils/timezone_utils.dart';
import 'dashboard_icons.dart';

/// Apple-inspired dashboard header.
///
/// Layout:
/// - Brand row: 40dp brand tile + "FarmMate AI" (17sp w600) + tagline
///   (12sp w400) on the left; notification bell + 40dp avatar on the
///   right — all vertically centered.
/// - Below: the geographical local date in sentence case (13sp, muted),
///   then a 29sp w600 personal greeting with the user's name.
///
/// Date resolution: [timezone] is the user's *geographical* timezone —
/// the current verified GPS zone, or the last-known GPS zone (clearly
/// identified with a localized "last known" suffix). We never silently
/// substitute a farm, device or server timezone; when no geographical zone
/// can be resolved the date row is omitted entirely (neutral presentation).
class DashboardHeader extends StatelessWidget {
  const DashboardHeader({
    super.key,
    required this.greeting,
    required this.fullName,
    required this.onOpenProfile,
    this.onOpenNotifications,
    this.timezone,
    this.isLastKnownTimezone = false,
  });

  final String greeting;
  final String fullName;
  final VoidCallback? onOpenProfile;
  final VoidCallback? onOpenNotifications;

  /// IANA timezone id resolved from the user's GPS coordinates (current
  /// verified zone, or the last-known GPS zone).
  final String? timezone;

  /// True when [timezone] is the last-known GPS zone rather than the
  /// current response's zone — the date is labelled accordingly.
  final bool isLastKnownTimezone;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final name = fullName.trim().isEmpty
        ? l10n.t('farmerFallback')
        : fullName.trim();
    final firstName = name.split(RegExp(r'\s+')).first;
    final cleanGreeting = greeting.trim().replaceAll(RegExp(r'[!,.]+$'), '');
    final displayGreeting = cleanGreeting.isEmpty
        ? l10n.t('greetingFallback')
        : cleanGreeting;
    final initials = _initials(name);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ------------------------------------------------------
        // Brand row
        // ------------------------------------------------------
        Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colors.primaryAction,
                borderRadius: BorderRadius.circular(12),
              ),
              child: DashboardGlyph(
                DashboardIconRole.brandLogo,
                color: colors.onAccent,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    l10n.t('appName'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.3,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    l10n.t('homeTagline'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _NotificationBell(onTap: onOpenNotifications),
            const SizedBox(width: 10),
            _ProfileAvatar(initials: initials, onTap: onOpenProfile),
          ],
        ),
        const SizedBox(height: 18),
        // ------------------------------------------------------
        // Geographical local date (sentence case)
        // ------------------------------------------------------
        // Omitted entirely when no geographical timezone is available
        // (neutral presentation — no device/date fallback).
        if (timezone?.isNotEmpty ?? false)
          Text(
            '${farmLocalToday(timezone!)?.formatLong() ?? ""}'
            '${isLastKnownTimezone ? " · ${l10n.t('lastKnown')}" : ""}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              height: 1.3,
            ),
          ),
        const SizedBox(height: 4),
        // ------------------------------------------------------
        // Greeting
        // ------------------------------------------------------
        Text(
          '$displayGreeting,\n$firstName',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 29,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
            height: 1.12,
          ),
        ),
      ],
    );
  }
}

/// Notification bell. Opens the notification centre when the shell wires it;
/// otherwise it surfaces an honest placeholder message.
class _NotificationBell extends StatelessWidget {
  const _NotificationBell({this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Material(
      color: colors.fillSubtle,
      shape: const CircleBorder(),
      child: InkWell(
        key: const Key('home_notification_button'),
        customBorder: const CircleBorder(),
        onTap:
            onTap ??
            () {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(context.l10n.t('notificationsUnavailable')),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
            },
        child: SizedBox(
          width: 40,
          height: 40,
          child: DashboardGlyph(
            DashboardIconRole.notification,
            color: colors.textPrimary,
            size: 22,
          ),
        ),
      ),
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({required this.initials, required this.onTap});

  final String initials;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final avatar = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: colors.fillSubtle,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
      ),
    );

    if (onTap == null) {
      return avatar;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('home_profile_button'),
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: avatar,
      ),
    );
  }
}

String _initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList();

  if (parts.isEmpty) {
    return 'F';
  }

  if (parts.length == 1) {
    return parts.first.substring(0, 1).toUpperCase();
  }

  return '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'
      .toUpperCase();
}
