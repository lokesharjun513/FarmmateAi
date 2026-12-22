import 'package:flutter/material.dart';

import '../theme/theme_mode_provider.dart';

/// Persisted app language (English / Telugu / Hindi).
///
/// The language is a device preference stored in secure storage alongside
/// appearance. Backend notifications are localized independently from the
/// farmer's stored `preferred_language`.
class LocaleProvider extends ChangeNotifier {
  LocaleProvider({AppPreferences? preferences, String initial = 'en'})
    : _preferences = preferences ?? AppPreferences(),
      _languageCode = initial;

  final AppPreferences _preferences;

  String _languageCode;
  bool _loaded = false;

  String get languageCode => _languageCode;

  bool get isLoaded => _loaded;

  Locale get locale => Locale(_languageCode);

  Future<void> load() async {
    try {
      _languageCode = await _preferences.getLanguageCode();
    } catch (_) {
      _languageCode = 'en';
    }

    _loaded = true;
    notifyListeners();
  }

  Future<void> setLanguageCode(String code) async {
    if (!['en', 'te', 'hi'].contains(code) || code == _languageCode) {
      return;
    }

    _languageCode = code;
    notifyListeners();

    try {
      await _preferences.setLanguageCode(code);
    } catch (_) {
      // Keep the in-memory choice; it will not survive a restart.
    }
  }
}
