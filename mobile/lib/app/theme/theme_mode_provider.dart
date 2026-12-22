import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Durable, account-independent app preferences.
///
/// `flutter_secure_storage` is already a project dependency and is used
/// for the auth token, so appearance preferences reuse it instead of
/// introducing a new persistence package. Only small scalar values are
/// stored here.
class AppPreferences {
  static const String _themeModeKey = 'app_theme_mode';
  static const String _languageKey = 'app_language_code';

  final FlutterSecureStorage _storage;

  AppPreferences({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  Future<ThemeMode> getThemeMode() async {
    final value = await _storage.read(key: _themeModeKey);

    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await _storage.write(key: _themeModeKey, value: mode.name);
  }

  Future<String> getLanguageCode() async {
    final value = await _storage.read(key: _languageKey);

    return ['en', 'te', 'hi'].contains(value) ? value! : 'en';
  }

  Future<void> setLanguageCode(String code) async {
    if (!['en', 'te', 'hi'].contains(code)) return;

    await _storage.write(key: _languageKey, value: code);
  }
}

/// Persisted Light / Dark / System appearance.
class ThemeModeProvider extends ChangeNotifier {
  ThemeModeProvider({
    AppPreferences? preferences,
    ThemeMode initial = ThemeMode.system,
  }) : _preferences = preferences ?? AppPreferences(),
       _mode = initial;

  final AppPreferences _preferences;

  ThemeMode _mode;
  bool _loaded = false;

  ThemeMode get mode => _mode;
  bool get isLoaded => _loaded;

  Future<void> load() async {
    try {
      _mode = await _preferences.getThemeMode();
    } catch (_) {
      _mode = ThemeMode.system;
    }

    _loaded = true;
    notifyListeners();
  }

  Future<void> setMode(ThemeMode mode) async {
    if (_mode == mode) return;

    _mode = mode;
    notifyListeners();

    try {
      await _preferences.setThemeMode(mode);
    } catch (_) {
      // Keep the in-memory choice; it simply will not survive restart.
    }
  }
}
