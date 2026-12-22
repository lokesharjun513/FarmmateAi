import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';

/// Sync footer for the Home dashboard.
///
/// The time always comes from [lastUpdated] (a provider timestamp) and never
/// from the device clock. It is rendered in 12-hour form through
/// [MaterialLocalizations], so AM/PM follows the active locale.
class LiquidSyncFooter extends StatelessWidget {
  const LiquidSyncFooter({
    super.key,
    this.lastUpdated,
    this.isStale = false,
    this.isOffline = false,
    this.onRetry,
  });

  final DateTime? lastUpdated;
  final bool isStale;
  final bool isOffline;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;

    final updatedAt = lastUpdated;
    final time = updatedAt == null
        ? null
        : TimeOfDay.fromDateTime(updatedAt.toLocal()).format(context);

    final statusLabel = isOffline
        ? l10n.t('lhOffline')
        : isStale
        ? l10n.t('lhStaleData')
        : null;

    if (time == null && statusLabel == null && onRetry == null) {
      return const SizedBox.shrink();
    }

    return Center(
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: DashboardMetrics.s2,
        runSpacing: DashboardMetrics.s1,
        children: [
          if (time != null)
            Text(
              l10n.t('lhLastUpdated', {'time': time}),
              textAlign: TextAlign.center,
              style: DashboardType.caption(tokens.inkTertiary),
            ),
          if (statusLabel != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: isOffline ? tokens.inkTertiary : tokens.turmeric,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  statusLabel,
                  style: DashboardType.caption(tokens.inkSecondary),
                ),
              ],
            ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: tokens.paddy,
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                l10n.t('lhRetry'),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
