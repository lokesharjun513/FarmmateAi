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

void main() {
  for (final language in ['en', 'te', 'hi']) {
    for (final brightness in Brightness.values) {
      testWidgets('$language $brightness temperature units and missing values', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1000, 6000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final locale = Locale(language);
        final l10n = AppLocalizations(locale);
        final numbers = FarmNumbers.forLocale(locale);
        final now = DateTime.utc(2026, 12, 29, 6);
        const values = [23.9, 0.0, -4.6, 2.5, -2.5];
        const rounded = [24, 0, -5, 3, -3];
        final weather = CurrentWeatherModel.fromJson({
          'temperature': 23.9,
          'feels_like': -4.6,
          'timezone': 'Asia/Kolkata',
          'weather_condition': 'Clear',
          'weather_code': 0,
          'hourly_forecast': [
            for (var i = 0; i < values.length; i++)
              {
                'time': now.add(Duration(hours: i)).toIso8601String(),
                'temperature': values[i],
                'weather_condition': 'Clear',
              },
            {'time': now.add(const Duration(hours: 6)).toIso8601String()},
          ],
          'daily_forecast': [
            {
              'date': now.toIso8601String(),
              'min_temperature': -4.6,
              'max_temperature': 23.9,
              'average_temperature': 0,
            },
          ],
        });
        // Missing hourly values are omitted, never fabricated as zero.
        expect(weather.hourlyForecast.length, values.length);
        expect(weather.hourlyForecast.map((hour) => hour.temperature), values);
        final repo = _Repository(weather);
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            theme: brightness == Brightness.dark
                ? FarmMateTheme.dark
                : FarmMateTheme.light,
            home: ChangeNotifierProvider(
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
        );
        await tester.pumpAndSettle();
        for (final value in rounded) {
          expect(find.text('${numbers.whole(value)}\u00B0'), findsWidgets);
          expect(find.text('${numbers.whole(value)}?'), findsNothing);
        }
        expect(
          find.text('${numbers.whole(-5)}\u00B0 / ${numbers.whole(24)}\u00B0'),
          findsOneWidget,
        );
        expect(
          find.text(l10n.t('feelsLikeTemp', {'temp': numbers.whole(-5)})),
          findsOneWidget,
        );
        expect(
          l10n.t('feelsLikeTemp', {'temp': numbers.whole(-5)}),
          contains('\u00B0C'),
        );
        // Absent dew point, heat index and wind chill retain localized labels.
        expect(find.text(l10n.t('unavailable')), findsWidgets);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
