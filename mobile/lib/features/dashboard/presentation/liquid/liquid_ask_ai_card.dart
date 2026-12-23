import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import 'press_scale.dart';

/// Premium "Ask FarmMate AI" card.
///
/// The navy gradient is deliberately independent of the dashboard tokens so
/// the card keeps the same high-contrast, premium look in light and dark
/// mode. The whole card is tappable; the gold arrow is decorative.
class LiquidAskAiCard extends StatelessWidget {
  const LiquidAskAiCard({super.key, required this.onTap});

  final VoidCallback onTap;

  static const List<Color> _navyGradient = [
    Color(0xFF0A1730),
    Color(0xFF14294F),
    Color(0xFF23406E),
  ];
  static const Color _gold = Color(0xFFF2B632);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final radius = BorderRadius.circular(DashboardMetrics.cardRadius);

    void handleTap() {
      HapticFeedback.selectionClick();
      onTap();
    }

    return Semantics(
      button: true,
      label: l10n.t('ltAskAiAction'),
      onTap: handleTap,
      child: ExcludeSemantics(
        child: PressScale(
          child: Material(
            color: Colors.transparent,
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: _navyGradient,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33101A2C),
                    blurRadius: 24,
                    spreadRadius: -10,
                    offset: Offset(0, 12),
                  ),
                ],
              ),
              child: InkWell(
                key: const Key('home_ask_farmmate_button'),
                onTap: handleTap,
                borderRadius: radius,
                child: Padding(
                  padding: const EdgeInsets.all(DashboardMetrics.s5 - 2),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _gold.withValues(alpha: 0.14),
                          border: Border.all(
                            color: _gold.withValues(alpha: 0.36),
                          ),
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            color: _gold,
                            size: 24,
                          ),
                        ),
                      ),
                      const SizedBox(width: DashboardMetrics.s3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              l10n.t('ltAskAiTitle'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              l10n.t('ltAskAiSubtitle'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: 13.5,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: DashboardMetrics.s2),
                      Container(
                        width: 44,
                        height: 44,
                        decoration: const BoxDecoration(
                          color: _gold,
                          shape: BoxShape.circle,
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            color: Color(0xFF0A1730),
                            size: 22,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
