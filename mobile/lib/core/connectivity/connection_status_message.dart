import '../../app/localization/app_localizations.dart';
import 'connection_experience_controller.dart';

/// Pure, elapsed-time status messaging for the branded connection screen.
///
/// The emotional headline never changes; only this reassuring status line does.
/// Real connection states override the elapsed-time bands when they carry a
/// more accurate message (offline, or extended server failure). No percentages
/// or invented progress are ever shown.
String connectionStatusMessage({
  required ConnectionExperienceState state,
  required Duration elapsed,
  required AppLocalizations l10n,
}) {
  switch (state) {
    case ConnectionExperienceState.internetUnavailable:
      return l10n.t('connOfflineStatus');
    case ConnectionExperienceState.extendedServerFailure:
      return l10n.t('connStatusExtended');
    case ConnectionExperienceState.backendReady:
      return l10n.t('connReadyStatus');
    case ConnectionExperienceState.checkingConnection:
    case ConnectionExperienceState.connectingToServer:
    case ConnectionExperienceState.waitingForBackendReadiness:
      break;
  }

  final seconds = elapsed.inSeconds;
  if (seconds < 5) return l10n.t('connStatus0');
  if (seconds < 15) return l10n.t('connStatus1');
  if (seconds < 30) return l10n.t('connStatus2');
  if (seconds < 60) return l10n.t('connStatus3');
  if (seconds < 120) return l10n.t('connStatus4');
  return l10n.t('connStatusExtended');
}
