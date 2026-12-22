import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../data/models/task_models.dart';
import '../../providers/task_provider.dart';
import 'activity_details_screen.dart';

/// Loads one activity by id and shows its details.
///
/// The backend enforces ownership, so an id from another account resolves
/// to "not found" rather than exposing data. A missing/deleted activity
/// falls back to the notification centre with an explanation.
class ActivityDeepLinkScreen extends StatefulWidget {
  const ActivityDeepLinkScreen({super.key, required this.activityId});

  final String activityId;

  @override
  State<ActivityDeepLinkScreen> createState() => _ActivityDeepLinkScreenState();
}

class _ActivityDeepLinkScreenState extends State<ActivityDeepLinkScreen> {
  FarmActivityItemModel? _activity;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final provider = context.read<TaskProvider>();
    final activity = await provider.loadActivityById(widget.activityId);

    if (!mounted) return;

    setState(() {
      _activity = activity;
      _loading = false;
      _error = activity == null ? (provider.syncMessage ?? '') : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final activity = _activity;

    if (_loading) {
      return Scaffold(
        backgroundColor: context.colors.systemBackground,
        body: const SafeArea(child: Center(child: CircularProgressIndicator())),
      );
    }

    if (activity != null) {
      return ActivityDetailsScreen(activity: activity);
    }

    final colors = context.colors;
    final l10n = context.l10n;

    return Scaffold(
      backgroundColor: colors.systemBackground,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.notifications_off_outlined,
                size: 48,
                color: colors.textTertiary,
              ),
              const SizedBox(height: 16),
              Text(
                l10n.t('activityUnavailable'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                l10n.t('activityUnavailableHint'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              if ((_error ?? '').isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textTertiary, fontSize: 12),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton(onPressed: _load, child: Text(l10n.t('tryAgain'))),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => context.go('/notifications'),
                child: Text(l10n.t('notifications')),
              ),
              TextButton(
                onPressed: () => context.go('/dashboard'),
                child: Text(l10n.t('goHome')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
