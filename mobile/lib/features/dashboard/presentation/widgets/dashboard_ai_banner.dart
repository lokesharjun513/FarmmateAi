import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import 'dashboard_icons.dart';

/// "Ask FarmMate AI" banner.
///
/// A calm, high-contrast Intelligence card: the AI glyph in a tinted circle,
/// a short title and supporting line, and a forward arrow. Fully tappable and
/// leads to the Ask FarmMate screen. Uses semantic tokens so both appearances
/// stay legible without inverting the design.
class DashboardAiBanner extends StatelessWidget {
  const DashboardAiBanner({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final background = colors.isDark ? colors.surface : colors.textPrimary;
    final foreground = colors.isDark ? colors.textPrimary : colors.onAccent;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('home_ask_farmmate_button'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Ink(
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: colors.green.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: DashboardGlyph(
                    DashboardIconRole.ai,
                    color: colors.green,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.t('askFarmMateAi'),
                        style: TextStyle(
                          color: foreground,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.t('personalFarmingAssistant'),
                        style: TextStyle(
                          color: foreground.withValues(alpha: 0.68),
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                DashboardGlyph(
                  DashboardIconRole.arrowForward,
                  color: foreground.withValues(alpha: 0.85),
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
