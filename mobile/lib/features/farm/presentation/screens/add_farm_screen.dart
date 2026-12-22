import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../shared/widgets/ios/ios_layout.dart';
import '../../../weather/location_service.dart';
import '../../data/farm_repository.dart';
import '../../providers/farm_provider.dart';
import '../widgets/add_farm_form.dart';

class AddFarmScreen extends StatelessWidget {
  const AddFarmScreen({
    super.key,
    this.repository,
    this.initialLocation,
    this.isPrimary,
  });

  final FarmRepository? repository;
  final LocationData? initialLocation;

  /// Explicit primary intent. When null, the farm is primary only when the
  /// current farmer has no farms (or no FarmProvider is available).
  final bool? isPrimary;

  bool _resolveIsPrimary(BuildContext context) {
    if (isPrimary != null) {
      return isPrimary!;
    }

    try {
      return context.read<FarmProvider>().farms.isEmpty;
    } catch (_) {
      return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return IOSPage(
      title: l10n.t('farmAdd'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          FarmMateMetrics.screenMargin,
          8,
          FarmMateMetrics.screenMargin,
          0,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: AddFarmForm(
              repository: repository,
              initialLocation: initialLocation?.toFarmLocationData(),
              isPrimary: _resolveIsPrimary(context),
              successActionLabel: l10n.t('farmGoToDashboard'),
              onContinue: (_) {
                Navigator.of(context).pop(true);
              },
            ),
          ),
        ),
      ),
    );
  }
}
