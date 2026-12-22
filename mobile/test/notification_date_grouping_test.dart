import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/notifications/data/models/notification_model.dart';
import 'package:mobile/features/notifications/data/notification_repository.dart';
import 'package:mobile/features/notifications/presentation/notification_date_grouping.dart';
import 'package:mobile/features/notifications/presentation/screens/notification_centre_screen.dart';
import 'package:mobile/features/notifications/providers/notification_provider.dart';
import 'package:provider/provider.dart';

class _FixedRepository extends NotificationRepository {
  @override
  Future<List<AppNotification>> list({bool unreadOnly = false}) async => [
    AppNotification(
      id: 'n-1',
      title: 'Today item',
      message: 'Today.',
      type: AppNotificationType.system,
      priority: 'HIGH',
      isRead: false,
      createdAt: DateTime(2026, 12, 20, 6),
    ),
    AppNotification(
      id: 'n-2',
      title: 'Yesterday item',
      message: 'Yesterday.',
      type: AppNotificationType.weather,
      priority: 'LOW',
      isRead: true,
      createdAt: DateTime(2026, 12, 19, 18),
    ),
  ];

  @override
  Future<int> unreadCount() async => 1;

  @override
  Future<AppNotification> markRead(String id) async =>
      (await list()).firstWhere((item) => item.id == id);

  @override
  Future<void> markAllRead() async {}
}

Future<void> _pumpCentre(
  WidgetTester tester, {
  required DateTime now,
  required bool dark,
}) async {
  final provider = NotificationProvider(repository: _FixedRepository());
  addTearDown(provider.dispose);

  await tester.pumpWidget(
    ChangeNotifierProvider<NotificationProvider>.value(
      value: provider,
      child: MaterialApp(
        theme: dark ? FarmMateTheme.dark : FarmMateTheme.light,
        home: NotificationCentreScreen(now: () => now),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  const en = AppLocalizations(Locale('en'));

  group('notificationDayLabel', () {
    final now = DateTime(2026, 12, 20, 12);

    test('groups today, yesterday, older and missing dates', () {
      expect(
        notificationDayLabel(
          createdAt: DateTime(2026, 12, 20, 0, 0),
          now: now,
          l10n: en,
        ),
        'TODAY',
      );
      expect(
        notificationDayLabel(
          createdAt: DateTime(2026, 12, 20, 23, 59),
          now: now,
          l10n: en,
        ),
        'TODAY',
      );
      expect(
        notificationDayLabel(
          createdAt: DateTime(2026, 12, 19, 23, 59),
          now: now,
          l10n: en,
        ),
        'YESTERDAY',
      );
      final older = DateTime(2026, 12, 18, 23, 59);
      expect(
        notificationDayLabel(createdAt: older, now: now, l10n: en),
        en.formatDate(older),
      );
      expect(
        notificationDayLabel(createdAt: null, now: now, l10n: en),
        'EARLIER',
      );
    });

    test('midnight boundary moves TODAY to YESTERDAY', () {
      final createdAt = DateTime(2026, 12, 20, 23, 59, 59);

      expect(
        notificationDayLabel(
          createdAt: createdAt,
          now: DateTime(2026, 12, 20, 23, 59, 59),
          l10n: en,
        ),
        'TODAY',
      );
      expect(
        notificationDayLabel(
          createdAt: createdAt,
          now: DateTime(2026, 12, 21, 0, 0, 1),
          l10n: en,
        ),
        'YESTERDAY',
      );
    });

    test('date rollover is deterministic for the same instant', () {
      final createdAt = DateTime(2026, 1, 2, 10);

      for (var offset = 0; offset < 5; offset++) {
        final label = notificationDayLabel(
          createdAt: createdAt,
          now: DateTime(2026, 1, 2 + offset, 18),
          l10n: en,
        );
        if (offset == 0) {
          expect(label, 'TODAY');
        } else if (offset == 1) {
          expect(label, 'YESTERDAY');
        } else {
          expect(label, en.formatDate(createdAt));
        }
      }
    });

    test('calendar-day arithmetic is DST-safe', () {
      // 23h and 25h local days must still count as one calendar day.
      expect(
        notificationDayLabel(
          createdAt: DateTime(2026, 3, 8, 12),
          now: DateTime(2026, 3, 9, 11),
          l10n: en,
        ),
        'YESTERDAY',
      );
      expect(
        notificationDayLabel(
          createdAt: DateTime(2026, 10, 31, 12),
          now: DateTime(2026, 11, 1, 13),
          l10n: en,
        ),
        'YESTERDAY',
      );
    });

    test('English, Telugu and Hindi keep catalog and locale date format', () {
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = AppLocalizations(locale);

        expect(
          notificationDayLabel(
            createdAt: DateTime(2026, 12, 20, 8),
            now: now,
            l10n: l10n,
          ),
          l10n.t('todayUpper'),
          reason: 'today label for ${locale.languageCode}',
        );
        expect(
          notificationDayLabel(
            createdAt: DateTime(2026, 12, 19, 8),
            now: now,
            l10n: l10n,
          ),
          l10n.t('yesterdayUpper'),
          reason: 'yesterday label for ${locale.languageCode}',
        );
        final older = DateTime(2025, 6, 3, 8);
        expect(
          notificationDayLabel(createdAt: older, now: now, l10n: l10n),
          l10n.formatDate(older),
          reason: 'older date format for ${locale.languageCode}',
        );
      }
    });
  });

  group('NotificationCentreScreen clock injection', () {
    testWidgets('light and dark themes render the same deterministic groups', (
      tester,
    ) async {
      for (final dark in [false, true]) {
        await _pumpCentre(
          tester,
          now: DateTime(2026, 12, 20, 12),
          dark: dark,
        );

        expect(find.text('TODAY'), findsOneWidget);
        expect(find.text('YESTERDAY'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('injected date rolls groups forward deterministically', (
      tester,
    ) async {
      await _pumpCentre(
        tester,
        now: DateTime(2026, 12, 20, 23, 59),
        dark: false,
      );
      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('YESTERDAY'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());

      await _pumpCentre(
        tester,
        now: DateTime(2026, 12, 21, 0, 1),
        dark: false,
      );
      expect(find.text('TODAY'), findsNothing);
      expect(find.text('YESTERDAY'), findsOneWidget);
      expect(
        find.text(en.formatDate(DateTime(2026, 12, 19, 18))),
        findsOneWidget,
      );
    });
  });
}
