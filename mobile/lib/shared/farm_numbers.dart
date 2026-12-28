import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app/localization/app_localizations.dart';

/// Display only. Form fields, API payloads and coordinates use raw values.
class FarmNumbers {
  FarmNumbers._(String locale)
    : _whole = NumberFormat('#,##,##0', locale),
      _area = NumberFormat('#,##,##0.##', locale),
      _tenths = NumberFormat('#,##,##0.0', locale),
      _money = NumberFormat('₹#,##,##0.00', locale);

  static final _cache = <String, FarmNumbers>{};
  static FarmNumbers of(BuildContext context) =>
      forLocale(Localizations.localeOf(context));
  static FarmNumbers forLocale(Locale locale) {
    final language = locale.languageCode;
    return _cache.putIfAbsent(
      language,
      () => FarmNumbers._(language == 'en' ? 'en_IN' : language),
    );
  }

  final NumberFormat _whole, _area, _tenths, _money;
  String whole(num value) => _whole.format(value.round());
  String area(num value) => _area.format(value);
  String areaWithUnit(num? value, String? unit, AppLocalizations l10n) {
    if (value == null || !value.isFinite) {
      return l10n.t('farmAreaUnavailable');
    }

    final normalized = unit?.trim().toLowerCase() ?? '';
    final singular = value == 1;
    final unitLabel = switch (normalized) {
      '' || 'acre' || 'acres' => l10n.t(singular ? 'farmAcre' : 'farmAcres'),
      'hectare' ||
      'hectares' => l10n.t(singular ? 'farmHectare' : 'farmHectares'),
      'gunta' || 'guntas' => l10n.t(singular ? 'farmGunta' : 'farmGuntas'),
      'cent' || 'cents' => l10n.t(singular ? 'farmCent' : 'farmCents'),
      'sq yard' ||
      'sq yards' => l10n.t(singular ? 'farmSqYard' : 'farmSqYards'),
      _ => unit!.trim(),
    };

    return '${area(value)} $unitLabel';
  }

  String tenths(num value) => _tenths.format(value);
  String percent(num points) => '${whole(points)}%';

  TextSpan rupees(num amount, TextStyle style) {
    final text = _money.format(amount);
    final split = text.lastIndexOf(_money.symbols.DECIMAL_SEP);
    return TextSpan(
      text: text.substring(0, split),
      style: style,
      children: [
        TextSpan(
          text: text.substring(split),
          style: TextStyle(
            fontSize: (style.fontSize ?? 16) * .8,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );
  }
}
