import 'package:flutter/material.dart';

import '../liquid/liquid_dashboard_screen.dart';

/// Home tab entry point.
///
/// Kept as a stable public widget (constructor and callbacks unchanged) while
/// the P4.11 Liquid Glass implementation lives in
/// `presentation/liquid/liquid_dashboard_screen.dart`.
class HomeTab extends StatelessWidget {
  const HomeTab({
    super.key,
    this.clock,
    this.onOpenProfile,
    this.onOpenNotifications,
    this.onFarmCreated,
    this.onOpenFarms,
    this.onOpenTasks,
  });

  final DateTime Function()? clock;
  final VoidCallback? onOpenProfile;
  final VoidCallback? onOpenNotifications;
  final VoidCallback? onFarmCreated;
  final VoidCallback? onOpenFarms;
  final VoidCallback? onOpenTasks;

  @override
  Widget build(BuildContext context) {
    return LiquidDashboardScreen(
      clock: clock,
      onOpenProfile: onOpenProfile,
      onOpenNotifications: onOpenNotifications,
      onFarmCreated: onFarmCreated,
      onOpenFarms: onOpenFarms,
      onOpenTasks: onOpenTasks,
    );
  }
}
