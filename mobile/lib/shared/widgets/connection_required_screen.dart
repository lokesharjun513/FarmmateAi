import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import '../../app/localization/app_localizations.dart';
import '../../app/theme/app_colors.dart';
import '../../app/theme/dashboard_tokens.dart';
import '../../app/theme/farm_motion.dart';
import '../../app/theme/farmmate_theme.dart';
import '../../core/connectivity/connection_experience_controller.dart';
import '../../core/connectivity/connection_status_message.dart';
import '../../core/connectivity/network_settings.dart';
import 'farm_mate_brand_tile.dart';
import 'farmmate_journey_painting.dart';
import 'leaf_loading_icons.dart';

/// Which connection problem the connection experience represents.
enum ConnectionProblem {
  /// The device appears to have no usable network.
  noNetwork,

  /// Internet may work, but the FarmMate service is unreachable or not ready.
  serviceUnavailable,
}

/// Standalone, full-screen cinematic connection experience.
///
/// No AppBar, toolbar, back button or duplicate title. The cartoon story plays
/// once; the text-free golden sunrise frame then stays visible while the
/// backend is awaited. Flutter renders the localized headline, staggered leaf
/// loading icons and friendly status message outside the artwork.
class ConnectionRequiredScreen extends StatefulWidget {
  const ConnectionRequiredScreen({
    super.key,
    this.problem = ConnectionProblem.noNetwork,
    this.onTryAgain,
    this.onRecheck,
    this.isChecking = false,
    this.retrySeconds,
    this.networkSettings = const PlatformNetworkSettingsLauncher(),
    this.state,
    this.elapsed = Duration.zero,
    this.statusMessage,
    this.showManualRetry = false,
    this.allowStory = true,
    this.showFinalSuccessScene = false,
    this.transitionDuration = const Duration(milliseconds: 280),
    this.animationBuilder,
  });

  final ConnectionProblem problem;
  final VoidCallback? onTryAgain;

  /// Called after returning from system settings (also driven by app resume).
  final VoidCallback? onRecheck;

  final bool isChecking;
  final int? retrySeconds;
  final NetworkSettingsLauncher networkSettings;

  /// Centralized connection experience state, when driven by the controller.
  final ConnectionExperienceState? state;
  final Duration elapsed;

  /// Optional explicit override; otherwise derived from [state] and [elapsed].
  final String? statusMessage;

  /// Only show a manual retry when automatic recovery is not enough.
  final bool showManualRetry;

  /// False while permission dialogs are active: no story frames advance.
  final bool allowStory;

  /// Final sunrise success scene: artwork + headline only, no loading UI.
  final bool showFinalSuccessScene;
  final Duration transitionDuration;

  /// Optional override used by regression tests (e.g. painting failure).
  final WidgetBuilder? animationBuilder;

  @override
  State<ConnectionRequiredScreen> createState() =>
      _ConnectionRequiredScreenState();
}

class _ConnectionRequiredScreenState extends State<ConnectionRequiredScreen> {
  bool _storyComplete = false;

  bool get _noNetwork =>
      widget.problem == ConnectionProblem.noNetwork ||
      widget.state == ConnectionExperienceState.internetUnavailable;

  String _resolveStatus(AppLocalizations l10n) {
    if (widget.statusMessage != null) return widget.statusMessage!;
    if (widget.state != null) {
      return connectionStatusMessage(
        state: widget.state!,
        elapsed: widget.elapsed,
        l10n: l10n,
      );
    }
    return _noNetwork ? l10n.t('connOfflineStatus') : l10n.t('connStatus0');
  }

  void _onStoryComplete() {
    if (!mounted || _storyComplete) return;
    setState(() => _storyComplete = true);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final showManualRetry = widget.showManualRetry;
    final isChecking = widget.isChecking;
    final onTryAgain = widget.onTryAgain;
    final animationBuilder = widget.animationBuilder;
    final colors = context.colors;
    final l10n = context.l10n;
    final tokens = context.dash;
    final dark = colors.isDark;
    // Pure white in light mode blends seamlessly with the painting's irregular
    // white brushstroke edges; the dark canvas uses the approved dark token.
    final background = dark ? colors.systemBackground : Colors.white;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final message = _resolveStatus(l10n);
    final isSuccessScene = widget.showFinalSuccessScene;
    final extendedFailure =
        state == ConnectionExperienceState.extendedServerFailure;
    final isStaticBrand =
        !widget.allowStory && !isSuccessScene && !extendedFailure;
    final reveal =
        isSuccessScene || _storyComplete || reduceMotion || extendedFailure;
    final revealDuration = reduceMotion
        ? Duration.zero
        : widget.transitionDuration;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: FarmMateTheme.systemBars(Theme.of(context).brightness),
      child: Scaffold(
        key: const Key('connection_required_screen'),
        backgroundColor: background,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              const padding = EdgeInsets.symmetric(
                horizontal: FarmMateMetrics.s5,
                vertical: FarmMateMetrics.s3,
              );
              final viewport = padding.deflateSize(constraints.biggest);
              final artworkSize = (viewport.height * 0.52).clamp(
                0.0,
                viewport.width.clamp(0.0, 420.0),
              );
              final sectionGap = (viewport.height * 0.035).clamp(10.0, 26.0);
              return SingleChildScrollView(
                padding: padding,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: viewport.height),
                  child: Center(
                    child: AnimatedSize(
                      alignment: Alignment.topCenter,
                      duration: revealDuration,
                      curve: Curves.easeInOut,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 1. Brand section — compact official mark and name.
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const FarmMateBrandTile(size: 44),
                              const SizedBox(height: FarmMateMetrics.s1 + 2),
                              Text(
                                'FarmMate AI',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(
                                      color: colors.textPrimary,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                    ),
                              ),
                            ],
                          ),
                          if (!isStaticBrand) ...[
                            SizedBox(height: sectionGap),
                            // 2. Artwork section — 1:1 square painting, 94–96% width.
                            Center(
                              child: SizedBox.square(
                                dimension: artworkSize,
                                child:
                                    animationBuilder?.call(context) ??
                                    FarmMateJourneyPainting(
                                      onStoryComplete: _onStoryComplete,
                                      enabled:
                                          widget.allowStory ||
                                          isSuccessScene ||
                                          extendedFailure,
                                      forceSunrise: isSuccessScene,
                                      paused:
                                          state ==
                                          ConnectionExperienceState
                                              .extendedServerFailure,
                                      maxWidth: artworkSize,
                                      maxHeight: artworkSize,
                                    ),
                              ),
                            ),
                            SizedBox(height: sectionGap),
                            // 3. Message section — headline, staggered leaves, status.
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AnimatedOpacity(
                                  opacity: reveal ? 1 : 0,
                                  duration: revealDuration,
                                  curve: Curves.easeInOut,
                                  child: Transform.translate(
                                    offset: Offset(0, reveal ? 0 : 10),
                                    child: Semantics(
                                      header: true,
                                      child: Text(
                                        l10n.t('connHeadline'),
                                        textAlign: TextAlign.center,
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineMedium
                                            ?.copyWith(
                                              color: dark
                                                  ? colors.textPrimary
                                                  : AppColors.primary,
                                              fontWeight: FontWeight.w700,
                                              height: 1.15,
                                            ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (!isSuccessScene) ...[
                                  const SizedBox(height: FarmMateMetrics.s3),
                                  AnimatedOpacity(
                                    opacity: reveal ? 1 : 0,
                                    duration: revealDuration,
                                    curve: Curves.easeInOut,
                                    child: Transform.translate(
                                      offset: Offset(0, reveal ? 0 : 8),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          LeafLoadingIcons(
                                            active:
                                                !reduceMotion &&
                                                state !=
                                                    ConnectionExperienceState
                                                        .extendedServerFailure,
                                            color: dark
                                                ? tokens.paddyLight
                                                : DashboardTokens.light.paddy,
                                          ),
                                          const SizedBox(
                                            height: FarmMateMetrics.s2,
                                          ),
                                          AnimatedSwitcher(
                                            duration: reduceMotion
                                                ? Duration.zero
                                                : FarmMotion.standard,
                                            switchInCurve: Curves.easeInOut,
                                            switchOutCurve: Curves.easeInOut,
                                            child: Semantics(
                                              key: ValueKey(message),
                                              liveRegion: true,
                                              child: Text(
                                                message,
                                                textAlign: TextAlign.center,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodyMedium
                                                    ?.copyWith(
                                                      color:
                                                          colors.textSecondary,
                                                      height: 1.4,
                                                    ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                                if (!isSuccessScene &&
                                    (showManualRetry || _noNetwork)) ...[
                                  const SizedBox(height: FarmMateMetrics.s4),
                                  if (showManualRetry)
                                    FilledButton(
                                      key: const Key('connection_try_again'),
                                      onPressed: isChecking ? null : onTryAgain,
                                      style: FilledButton.styleFrom(
                                        backgroundColor: dark
                                            ? colors.primaryAction
                                            : DashboardNavTokens.centerButton,
                                        foregroundColor: dark
                                            ? colors.onAccent
                                            : Colors.white,
                                        minimumSize: const Size.fromHeight(51),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            FarmMateMetrics.buttonRadius,
                                          ),
                                        ),
                                        textStyle: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      child: isChecking
                                          ? Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                SizedBox(
                                                  width: 17,
                                                  height: 17,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: dark
                                                            ? colors.onAccent
                                                            : Colors.white,
                                                      ),
                                                ),
                                                const SizedBox(width: 10),
                                                Flexible(
                                                  child: Text(
                                                    l10n.t('connReconnecting'),
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ],
                                            )
                                          : Text(l10n.t('connTryAgain')),
                                    ),
                                  if (_noNetwork) ...[
                                    if (showManualRetry)
                                      const SizedBox(
                                        height: FarmMateMetrics.s2,
                                      ),
                                    OutlinedButton(
                                      key: const Key(
                                        'connection_network_settings',
                                      ),
                                      onPressed: () =>
                                          _openNetworkSettings(context),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: colors.primaryAction,
                                        minimumSize: const Size.fromHeight(48),
                                        side: BorderSide(
                                          color: colors.primaryAction
                                              .withValues(alpha: 0.35),
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            FarmMateMetrics.buttonRadius,
                                          ),
                                        ),
                                        textStyle: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      child: Text(
                                        l10n.t('connNetworkSettings'),
                                      ),
                                    ),
                                  ],
                                ],
                              ],
                            ),
                          ], // !isStaticBrand
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _openNetworkSettings(BuildContext context) async {
    final opened = await widget.networkSettings.open();

    if (!context.mounted) return;

    if (opened) {
      widget.onRecheck?.call();
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.colors;
        final l10n = dialogContext.l10n;
        return AlertDialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
          ),
          title: Text(l10n.t('connNetworkSettingsTitle')),
          content: Text(
            l10n.t('connNetworkSettingsHint'),
            style: TextStyle(color: colors.textSecondary, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.t('cancel')),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                widget.onRecheck?.call();
              },
              child: Text(l10n.t('connTryAgain')),
            ),
          ],
        );
      },
    );
  }
}
