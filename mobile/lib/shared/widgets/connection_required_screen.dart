import 'package:flutter/material.dart';

import '../../app/localization/app_localizations.dart';
import '../../app/theme/farmmate_theme.dart';
import '../../core/connectivity/network_settings.dart';

/// Which connection problem the full-screen experience represents.
enum ConnectionProblem {
  /// The device appears to have no usable network.
  noNetwork,

  /// Internet may work, but the FarmMate service is unreachable or not ready.
  serviceUnavailable,
}

/// Premium full-screen connection state for the online-first app.
///
/// It is a pure presentation widget: the connectivity controller decides the
/// state and the caller decides when to retry. It never claims the backend is
/// down because the device is offline, or vice versa.
class ConnectionRequiredScreen extends StatelessWidget {
  const ConnectionRequiredScreen({
    super.key,
    this.problem = ConnectionProblem.noNetwork,
    this.onTryAgain,
    this.onRecheck,
    this.isChecking = false,
    this.retrySeconds,
    this.networkSettings = const PlatformNetworkSettingsLauncher(),
  });

  final ConnectionProblem problem;
  final VoidCallback? onTryAgain;

  /// Called after returning from system settings (also driven by app resume).
  final VoidCallback? onRecheck;

  final bool isChecking;
  final int? retrySeconds;
  final NetworkSettingsLauncher networkSettings;

  bool get _noNetwork => problem == ConnectionProblem.noNetwork;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final title = _noNetwork
        ? l10n.t('connNotConnectedTitle')
        : l10n.t('connServiceUnavailableTitle');
    final description = _noNetwork
        ? l10n.t('connNotConnectedBody')
        : l10n.t('connServiceUnavailableBody');
    final supporting = _noNetwork
        ? l10n.t('connSupporting')
        : l10n.t('connServiceWaking');

    return Scaffold(
      key: const Key('connection_required_screen'),
      backgroundColor: colors.systemBackground,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: FarmMateMetrics.s5,
                vertical: FarmMateMetrics.s5,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - FarmMateMetrics.s8,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.primaryAction.withValues(alpha: 0.10),
                          border: Border.all(
                            color: colors.primaryAction.withValues(alpha: 0.18),
                          ),
                        ),
                        child: Icon(
                          _noNetwork
                              ? Icons.wifi_off_rounded
                              : Icons.cloud_off_rounded,
                          size: 40,
                          color: colors.primaryAction,
                        ),
                      ),
                    ),
                    const SizedBox(height: FarmMateMetrics.s6),
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 27,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.6,
                          height: 1.15,
                        ),
                      ),
                    ),
                    const SizedBox(height: FarmMateMetrics.s3),
                    Text(
                      description,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 15,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: FarmMateMetrics.s3),
                    Text(
                      supporting,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: FarmMateMetrics.s7),
                    FilledButton(
                      key: const Key('connection_try_again'),
                      onPressed: isChecking ? null : onTryAgain,
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.primaryAction,
                        foregroundColor: colors.onAccent,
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
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SizedBox(
                                  width: 17,
                                  height: 17,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colors.onAccent,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Text(
                                    l10n.t(
                                      _noNetwork
                                          ? 'connChecking'
                                          : 'connReconnecting',
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            )
                          : Text(l10n.t('connTryAgain')),
                    ),
                    if (_noNetwork) ...[
                      const SizedBox(height: FarmMateMetrics.s2),
                      OutlinedButton(
                        key: const Key('connection_network_settings'),
                        onPressed: () => _openNetworkSettings(context),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colors.primaryAction,
                          minimumSize: const Size.fromHeight(51),
                          side: BorderSide(
                            color: colors.primaryAction.withValues(alpha: 0.45),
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
                        child: Text(l10n.t('connNetworkSettings')),
                      ),
                    ],
                    const SizedBox(height: FarmMateMetrics.s5),
                    Semantics(
                      liveRegion: true,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.autorenew_rounded,
                            size: 14,
                            color: colors.textTertiary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              retrySeconds != null
                                  ? l10n.t('connRetryIn', {
                                      'count': retrySeconds,
                                    })
                                  : l10n.t('connAutoReconnect'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: colors.textTertiary,
                                fontSize: 11.5,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _openNetworkSettings(BuildContext context) async {
    final opened = await networkSettings.open();

    if (!context.mounted) return;

    if (opened) {
      onRecheck?.call();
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
                onRecheck?.call();
              },
              child: Text(l10n.t('connTryAgain')),
            ),
          ],
        );
      },
    );
  }
}
