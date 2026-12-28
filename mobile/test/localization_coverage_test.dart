import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mobile/app/localization/app_localizations.dart';

void main() {
  test('supported locales are English, Telugu and Hindi', () {
    expect(AppLocalizations.supportedLocales.map((item) => item.languageCode), [
      'en',
      'te',
      'hi',
    ]);
  });

  test('every catalog key has Telugu and Hindi translations', () {
    final missing = AppLocalizations.missingTranslations;

    expect(
      missing,
      isEmpty,
      reason:
          'Missing translations (English fallback would be shown): '
          '${missing.map((language, keys) => MapEntry(language, keys.take(20).toList()))}',
    );
  });

  test('every key used by a widget exists in the catalog', () {
    final pattern = RegExp(r"""\.t\(\s*'([^']+)'""");

    final used = <String>{};

    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));

    for (final file in files) {
      final source = file.readAsStringSync();

      for (final match in pattern.allMatches(source)) {
        used.add(match.group(1)!);
      }
    }

    final missing = used.difference(AppLocalizations.allKeys).toList()..sort();

    expect(
      missing,
      isEmpty,
      reason: 'Keys used in widgets but missing from all catalogs: $missing',
    );
  });

  test('interpolation and unknown keys are safe', () {
    const l10n = AppLocalizations(Locale('en'));

    expect(l10n.t('changesWaiting', {'count': 3}), contains('3'));

    expect(l10n.t('__missing_key__'), '__missing_key__');
  });

  test('current-hour rain chance is localized', () {
    expect(
      AppLocalizations(const Locale('en')).t('lwRainChanceThisHour'),
      'Rain chance · This hour',
    );
    expect(
      AppLocalizations(const Locale('en')).t('rainChanceThisHour'),
      'Rain chance · This hour',
    );
    expect(
      AppLocalizations(const Locale('te')).t('lwRainChanceThisHour'),
      isNot('lwRainChanceThisHour'),
    );
    expect(
      AppLocalizations(const Locale('te')).t('rainChanceThisHour'),
      isNot('rainChanceThisHour'),
    );
    expect(
      AppLocalizations(const Locale('hi')).t('lwRainChanceThisHour'),
      isNot('lwRainChanceThisHour'),
    );
    expect(
      AppLocalizations(const Locale('hi')).t('rainChanceThisHour'),
      isNot('rainChanceThisHour'),
    );
  });

  test('dates are formatted per locale', () async {
    await initializeDateFormatting();

    final en = AppLocalizations(
      const Locale('en'),
    ).formatDate(DateTime(2026, 12, 19));
    final te = AppLocalizations(
      const Locale('te'),
    ).formatDate(DateTime(2026, 12, 19));
    final hi = AppLocalizations(
      const Locale('hi'),
    ).formatDate(DateTime(2026, 12, 19));

    expect(en, isNotEmpty);
    expect(te, isNotEmpty);
    expect(hi, isNotEmpty);
    expect({en, te, hi}.length, greaterThan(1));
  });
}
