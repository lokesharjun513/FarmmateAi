import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/app/theme/farm_motion.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../data/models/notification_model.dart';
import '../../providers/notification_provider.dart';
import '../notification_date_grouping.dart';

/// Apple-inspired notification centre.
///
/// Backend notification records stay authoritative; read state is only
/// updated locally after the server confirms (or rolled back on failure).
/// Activity reminders delivered by push deep-link through the existing
/// NotificationNavigation; in-app records do not yet carry entity ids, so
/// tapping one marks it read and stays in the centre.
class NotificationCentreScreen extends StatefulWidget {
  const NotificationCentreScreen({super.key, this.onOpenActivity, this.now});

  /// Opens an activity's details from a notification record. The callback
  /// is responsible for authorizing and navigating; null keeps the centre
  /// read-only (used by tests and embedded contexts).
  final Future<void> Function(String activityId)? onOpenActivity;

  /// Clock used for date grouping. Production uses the device clock;
  /// tests inject a fixed clock so TODAY/YESTERDAY groups are deterministic.
  final DateTime Function()? now;

  @override
  State<NotificationCentreScreen> createState() =>
      _NotificationCentreScreenState();
}

class _NotificationCentreScreenState extends State<NotificationCentreScreen> {
  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<NotificationProvider>().load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final provider = context.watch<NotificationProvider>();

    final items = provider.filtered;

    final grouped = <String, List<AppNotification>>{};

    for (final item in items) {
      grouped.putIfAbsent(_dayLabel(item.createdAt), () => []).add(item);
    }

    return Scaffold(
      backgroundColor: colors.systemBackground,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 12, 0),
              child: Row(
                children: [
                  IconButton(
                    key: const Key('notifications_back'),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.chevron_left_rounded,
                      color: colors.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      l10n.t('notifications'),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('notifications_mark_all'),
                    onPressed:
                        provider.unreadCount == 0 || provider.isMarkingAll
                        ? null
                        : provider.markAllRead,
                    child: Text(
                      provider.isMarkingAll
                          ? l10n.t('marking')
                          : l10n.t('markAllRead'),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
            if (provider.error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.separator),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.sync_problem_rounded,
                        size: 18,
                        color: colors.orange,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.t('unableRefresh'),
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: provider.isLoading
                            ? null
                            : () => provider.load(forceRefresh: true),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: colors.primaryAction,
                        ),
                        child: Text(l10n.t('retry')),
                      ),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
              child: SegmentedButton<NotificationFilter>(
                segments: [
                  ButtonSegment(
                    value: NotificationFilter.all,
                    label: Text(l10n.t('all')),
                  ),
                  ButtonSegment(
                    value: NotificationFilter.unread,
                    label: Text(
                      '${l10n.t('unread')}'
                      '${provider.unreadCount > 0 ? " (${provider.unreadCount})" : ""}',
                    ),
                  ),
                ],
                selected: {provider.filter},
                showSelectedIcon: false,
                onSelectionChanged: (values) {
                  provider.setFilter(values.first);
                },
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: colors.primaryAction,
                onRefresh: () => provider.load(forceRefresh: true),
                child: _buildBody(context, provider, grouped),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    NotificationProvider provider,
    Map<String, List<AppNotification>> grouped,
  ) {
    final colors = context.colors;

    if (provider.isLoading && provider.notifications.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: List.generate(
          5,
          (index) => Container(
            height: 76,
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
      );
    }

    if (provider.error != null && provider.notifications.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 60),
          Icon(Icons.cloud_off_rounded, size: 36, color: colors.critical),
          const SizedBox(height: 10),
          Text(
            provider.error!,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 14),
          Center(
            child: OutlinedButton(
              onPressed: () => provider.load(forceRefresh: true),
              child: Text(context.l10n.t('tryAgain')),
            ),
          ),
        ],
      );
    }

    if (grouped.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 70),
          Icon(
            provider.filter == NotificationFilter.unread
                ? Icons.mark_email_read_outlined
                : Icons.notifications_none_rounded,
            size: 40,
            color: colors.textTertiary,
          ),
          const SizedBox(height: 10),
          Text(
            provider.filter == NotificationFilter.unread
                ? context.l10n.t('noUnread')
                : context.l10n.t('noNotifications'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.l10n.t('notificationsHint'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 14,
              height: 1.4,
            ),
          ),
        ],
      );
    }

    // A single day can contain thousands of messages. Index lightweight
    // group offsets, not a Column of materialized rows for each day.
    final rows = [
      for (final group in grouped.entries)
        for (var i = -1; i < group.value.length; i++) (group, i),
    ];

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 26),
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final (group, i) = rows[index];
        if (i == -1) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(2, 12, 2, 7),
            child: Text(
              group.key.toUpperCase(),
              style: TextStyle(
                color: colors.textTertiary,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
              ),
            ),
          );
        }
        final notification = group.value[i];
        final last = i == group.value.length - 1;
        const radius = Radius.circular(18);
        return ListEntrance(
          index: index,
          child: PressScale(
            child: Container(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.vertical(
                  top: i == 0 ? radius : Radius.zero,
                  bottom: last ? radius : Radius.zero,
                ),
              ),
              child: Column(
                children: [
                  _NotificationRow(
                    notification: notification,
                    onTap: () async {
                      await provider.markRead(notification);

                      final activityId = notification.activityId;
                      final open = widget.onOpenActivity;

                      if (activityId != null &&
                          activityId.isNotEmpty &&
                          open != null &&
                          mounted) {
                        await open(activityId);
                      }
                    },
                  ),
                  if (!last)
                    Divider(height: 0.6, indent: 58, color: colors.separator),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _dayLabel(DateTime? value) {
    return notificationDayLabel(
      createdAt: value,
      now: (widget.now ?? DateTime.now)(),
      l10n: context.l10n,
    );
  }
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({required this.notification, required this.onTap});

  final AppNotification notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final (icon, color) = switch (notification.type) {
      AppNotificationType.aiAdvisor => (
        Icons.auto_awesome_rounded,
        colors.primaryAction,
      ),
      AppNotificationType.weather => (Icons.cloud_outlined, colors.blue),
      AppNotificationType.system => (
        Icons.settings_outlined,
        colors.textSecondary,
      ),
      AppNotificationType.government => (
        Icons.account_balance_outlined,
        colors.orange,
      ),
      AppNotificationType.disease => (
        Icons.health_and_safety_outlined,
        colors.critical,
      ),
    };

    final time = notification.createdAt?.toLocal();

    return InkWell(
      key: Key('notification_${notification.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 21, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          notification.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 15.5,
                            fontWeight: notification.isRead
                                ? FontWeight.w500
                                : FontWeight.w700,
                          ),
                        ),
                      ),
                      if (!notification.isRead)
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: colors.blue,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    notification.message,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                  if (time != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${time.hour.toString().padLeft(2, '0')}:'
                      '${time.minute.toString().padLeft(2, '0')}',
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
