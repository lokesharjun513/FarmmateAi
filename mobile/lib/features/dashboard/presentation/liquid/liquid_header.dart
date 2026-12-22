import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import '../widgets/dashboard_icons.dart';
import 'glass_container.dart';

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
            const _BrandTile(),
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
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    l10n.t('lhTagline'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.inkSecondary,
                      fontSize: 11.5,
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

/// "Hello," over the farmer's name. Empty names fall back to a localized
/// "Farmer"; long names stop at two lines with an ellipsis.
class LiquidGreeting extends StatelessWidget {
  const LiquidGreeting({super.key, required this.name, this.dateLabel});

  final String name;
  final String? dateLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;
    final trimmed = name.trim();
    final displayName = trimmed.isEmpty ? l10n.t('lhFarmerFallback') : trimmed;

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
          l10n.t('lhHello'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DashboardType.body(
            tokens.inkSecondary,
          ).copyWith(fontSize: 13, fontWeight: FontWeight.w500, height: 1.2),
        ),
        const SizedBox(height: 2),
        Text(
          displayName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: DashboardType.greeting(tokens.ink),
        ),
      ],
    );
  }
}

class _BrandTile extends StatelessWidget {
  const _BrandTile();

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
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            GlassContainer(
              width: 44,
              height: 44,
              padding: EdgeInsets.zero,
              borderRadius: BorderRadius.circular(DashboardMetrics.pillRadius),
              shadows: false,
              onTap: handleTap,
              child: Center(
                child: DashboardGlyph(
                  DashboardIconRole.notification,
                  color: tokens.ink,
                  size: 21,
                ),
              ),
            ),
            if (hasUnread)
              Positioned(
                top: 8,
                right: 9,
                child: IgnorePointer(
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: tokens.turmeric,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: tokens.isDark ? tokens.background : Colors.white,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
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
                    size: 20,
                  )
                : Text(
                    trimmed,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: tokens.ink,
                      fontSize: 13,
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
