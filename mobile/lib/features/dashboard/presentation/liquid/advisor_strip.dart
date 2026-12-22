import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import '../../data/models/dashboard_model.dart';

/// Dashboard advisor strip.
///
/// Distinguishes a missing farm or active crop (with an action) from a real
/// provider failure (with retry), and shows a compact loading state.
class AdvisorStrip extends StatelessWidget {
  const AdvisorStrip({
    super.key,
    required this.advisor,
    required this.isRefreshing,
    required this.onRetry,
    this.onAddFarm,
    this.onAddCrop,
  });

  final AdvisorDashboard advisor;
  final bool isRefreshing;
  final VoidCallback onRetry;
  final VoidCallback? onAddFarm;
  final VoidCallback? onAddCrop;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;

    final available = advisor.hasRecommendation;
    final reason = advisor.reason;
    final loading = isRefreshing && !available;

    late final String title;
    late final String body;
    String? actionLabel;
    VoidCallback? action;
    late final IconData icon;
    late final Color color;

    if (loading) {
      title = '';
      body = l10n.t('advisorLoading');
      icon = Icons.auto_awesome_rounded;
      color = tokens.paddy;
    } else if (available) {
      title = '';
      body = advisor.summary;
      icon = Icons.auto_awesome_rounded;
      color = tokens.paddy;
    } else if (reason == 'no_farm') {
      title = l10n.t('advisorNoFarmTitle');
      body = l10n.t('advisorNoFarmBody');
      actionLabel = l10n.t('addFarm');
      action = onAddFarm;
      icon = Icons.agriculture_outlined;
      color = tokens.inkTertiary;
    } else if (reason == 'no_active_crop') {
      title = l10n.t('advisorNoCropTitle');
      body = l10n.t('advisorNoCropBody');
      actionLabel = l10n.t('addCrop');
      action = onAddCrop;
      icon = Icons.eco_outlined;
      color = tokens.inkTertiary;
    } else {
      title = l10n.t('adviceUnavailable');
      body = l10n.t('adviceUnavailableSummary');
      actionLabel = l10n.t('retryShort');
      action = isRefreshing ? null : onRetry;
      icon = Icons.info_outline_rounded;
      color = tokens.inkTertiary;
    }

    return Container(
      key: const Key('home_advisor_strip'),
      padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
      decoration: BoxDecoration(
        color: tokens.glassFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.glassBorder, width: 0.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (loading)
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: tokens.paddy,
              ),
            )
          else
            Icon(icon, size: 20, color: color),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title.isNotEmpty) ...[
                  Text(
                    title,
                    style: TextStyle(
                      color: tokens.ink,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  body,
                  style: TextStyle(
                    color: available && !loading
                        ? tokens.ink
                        : tokens.inkSecondary,
                    fontSize: available && !loading ? 13 : 12.5,
                    fontWeight: available && !loading
                        ? FontWeight.w500
                        : FontWeight.w400,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          if (actionLabel != null)
            TextButton(
              // Preserve the established retry key for provider failures.
              key: (reason == 'no_farm' || reason == 'no_active_crop')
                  ? const Key('home_advisor_action_button')
                  : const Key('home_advisor_retry_button'),
              onPressed: action,
              child: Text(actionLabel),
            ),
          if (available && !loading)
            Padding(
              padding: const EdgeInsets.only(right: 6, left: 6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: tokens.paddy.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  advisor.priority.isEmpty
                      ? ''
                      : advisor.priority[0] +
                            advisor.priority.substring(1).toLowerCase(),
                  style: TextStyle(
                    color: tokens.paddy,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
