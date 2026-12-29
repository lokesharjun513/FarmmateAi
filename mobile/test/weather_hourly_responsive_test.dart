import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';
import 'package:mobile/features/weather/presentation/screens/weather_detail_screen.dart';
import 'package:mobile/features/weather/providers/weather_provider.dart';
import 'package:mobile/features/weather/weather_detail_context.dart';
import 'package:mobile/shared/farm_numbers.dart';
import 'package:provider/provider.dart';

class _Repository extends WeatherRepository {
  _Repository(this.weather);
  final CurrentWeatherModel weather;

  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) async => weather;
}

const _widths = [320.0, 360.0, 390.0, 412.0, 480.0];
const _scales = [1.0, 1.3, 1.5];
const _languages = ['en', 'te', 'hi'];

CurrentWeatherModel _buildWeather(DateTime now) =>
    CurrentWeatherModel.fromJson({
      'temperature': 23.9,
      'feels_like': -4.6,
      'timezone': 'Asia/Kolkata',
      'weather_condition': 'Clear',
      'weather_code': 0,
      'hourly_forecast': [
        {
          'time': now.toIso8601String(),
          'temperature': 23.9,
          'rain_probability': 21,
          'weather_condition': 'Clear',
        },
        {
          'time': now.add(const Duration(hours: 1)).toIso8601String(),
          'temperature': 0.0,
          'rain_probability': 0,
          'weather_condition': 'Clear',
        },
        {
          'time': now.add(const Duration(hours: 2)).toIso8601String(),
          'temperature': -4.6,
          'weather_condition': 'Clear',
        },
      ],
    });

Future<void> _pump(
  WidgetTester tester, {
  required String language,
  required double width,
  required double scale,
  required Brightness brightness,
}) async {
  tester.view.physicalSize = Size(width, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final locale = Locale(language);
  final l10n = AppLocalizations(locale);
  final numbers = FarmNumbers.forLocale(locale);
  final now = DateTime.utc(2026, 12, 29, 6);
  final weather = _buildWeather(now);
  final repo = _Repository(weather);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: FarmMateTheme.light,
      darkTheme: FarmMateTheme.dark,
      themeMode: ThemeMode.system,
      home: MediaQuery(
        data: MediaQueryData.fromView(tester.view).copyWith(
          textScaler: TextScaler.linear(scale),
          platformBrightness: brightness,
        ),
        child: ChangeNotifierProvider(
          create: (_) => WeatherProvider(weatherRepository: repo),
          child: WeatherDetailScreen(
            repository: repo,
            now: () => now,
            initialContext: const WeatherDetailContext(
              latitude: 15.22704,
              longitude: 79.87483,
              label: 'Test farm',
              source: WeatherDetailSource.farm,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.text('${numbers.whole(24)}\u00B0'), findsWidgets);
  expect(find.text('${numbers.whole(0)}\u00B0'), findsWidgets);
  expect(find.text('${numbers.whole(-5)}\u00B0'), findsWidgets);
  expect(find.text('${numbers.whole(21)}%'), findsOneWidget);
  expect(find.text('${numbers.whole(0)}%'), findsOneWidget);
  expect(find.text(l10n.t('unavailable')), findsWidgets);
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
}

void main() {
  for (final language in _languages) {
    for (final width in _widths) {
      for (final scale in _scales) {
        testWidgets(
          '$language ${width.toInt()}dp x$scale Light hourly cards',
          (tester) => _pump(
            tester,
            language: language,
            width: width,
            scale: scale,
            brightness: Brightness.light,
          ),
        );
      }
    }
  }
  for (final language in _languages) {
    for (final brightness in Brightness.values) {
      testWidgets(
        '$language System $brightness theme hourly cards',
        (tester) => _pump(
          tester,
          language: language,
          width: 390,
          scale: 1.3,
          brightness: brightness,
        ),
      );
    }
  }
}
