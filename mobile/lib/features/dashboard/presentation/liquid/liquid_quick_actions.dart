import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import '../widgets/dashboard_icons.dart';
import 'glass_container.dart';

/// Four-column quick action dock: Add Crop, Add Farm, Farm Tasks, Ask AI.
///
/// One glass surface with hairline separators. Each column is at least 48dp
/// tall, carries its own semantics label and never overflows: captions are
/// scaled down to fit instead of wrapping.
class LiquidQuickActions extends StatelessWidget {
  const LiquidQuickActions({
    super.key,
    required this.onAddCrop,
    required this.onAddFarm,
    required this.onTasks,
    required this.onAskAi,
  });

  final VoidCallback onAddCrop;
  final VoidCallback onAddFarm;
  final VoidCallback onTasks;
  final VoidCallback onAskAi;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;

    return GlassContainer(
      borderRadius: BorderRadius.circular(DashboardMetrics.dockRadius),
      padding: const EdgeInsets.symmetric(vertical: DashboardMetrics.s3),
      child: Material(
        type: MaterialType.transparency,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _QuickAction(
                  key: const Key('quick_action_add_crop'),
                  icon: DashboardIconRole.quickAddCrop,
                  label: l10n.t('lhQuickAddCrop'),
                  onTap: onAddCrop,
                  filled: true,
                ),
              ),
              _DockSeparator(color: tokens.inkTertiary.withValues(alpha: 0.22)),
              Expanded(
                child: _QuickAction(
                  key: const Key('quick_action_add_farm'),
                  icon: DashboardIconRole.quickAddFarm,
                  label: l10n.t('lhQuickAddFarm'),
                  onTap: onAddFarm,
                ),
              ),
              _DockSeparator(color: tokens.inkTertiary.withValues(alpha: 0.22)),
              Expanded(
                child: _QuickAction(
                  key: const Key('quick_action_activities'),
                  icon: DashboardIconRole.quickTasks,
                  label: l10n.t('lhQuickTasks'),
                  onTap: onTasks,
                ),
              ),
              _DockSeparator(color: tokens.inkTertiary.withValues(alpha: 0.22)),
              Expanded(
                child: _QuickAction(
                  key: const Key('quick_action_ai_advice'),
                  icon: DashboardIconRole.quickAskAi,
                  label: l10n.t('lhQuickAskAi'),
                  onTap: onAskAi,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DockSeparator extends StatelessWidget {
  const _DockSeparator({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 0.5,
      margin: const EdgeInsets.symmetric(vertical: 6),
      color: color,
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.filled = false,
  });

  final DashboardIconRole icon;
  final String label;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    void handleTap() {
      HapticFeedback.selectionClick();
      onTap();
    }

    return PressScale(
      child: Semantics(
        button: true,
        label: label,
        onTap: handleTap,
        child: ExcludeSemantics(
          child: InkWell(
            onTap: handleTap,
            borderRadius: BorderRadius.circular(18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: filled
                          ? BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  tokens.paddyGradientStart,
                                  tokens.paddyGradientEnd,
                                ],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: tokens.paddy.withValues(alpha: 0.16),
                                  blurRadius: 14,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            )
                          : BoxDecoration(
                              shape: BoxShape.circle,
                              color: tokens.isDark
                                  ? tokens.paddy.withValues(alpha: 0.10)
                                  : Colors.transparent,
                              border: Border.all(
                                color: tokens.paddy.withValues(alpha: 0.45),
                              ),
                            ),
                      child: Center(
                        child: DashboardGlyph(
                          icon,
                          color: filled ? Colors.white : tokens.paddy,
                          size: 23,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          maxLines: 1,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: tokens.ink,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                          ),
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
    );
  }
}
