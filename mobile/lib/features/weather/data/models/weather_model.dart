class CurrentWeatherModel {
  final String location;
  final double latitude;
  final double longitude;

  /// Place name reported by the weather provider itself.
  final String? providerLocation;

  /// IANA timezone of the weather observation point (e.g.
  /// "Asia/Kolkata"). Used to render timestamps in the location's
  /// own wall-clock time instead of the device's zone.
  final String? timezone;

  /// When the provider last observed the conditions.
  final DateTime? lastUpdated;

  /// When this payload was fetched from the upstream provider (UTC).
  /// Distinct from lastUpdated: the provider's observation may be
  /// minutes older than the fetch itself.
  final DateTime? fetchedAt;

  final double temperature;
  final bool hasTemperature;
  final double? feelsLike;
  final int? humidity;
  final double windSpeed;
  final String? windDirection;
  final double? pressure;
  final double? visibility;
  final double? uvIndex;
  final double? precipitation;

  final double? dailyHigh;
  final double? dailyLow;

  final List<HourlyForecastModel> hourlyForecast;
  final List<DailyForecastModel> dailyForecast;

  final int weatherCode;

  /// Code sent when the backend provides no `weather_code`. Negative
  /// (unreachable as a real Open-Meteo code) so the classifier falls
  /// through to string matching instead of conflating "missing" with
  /// clear sky (code 0).
  static const int weatherCodeMissing = -1;
  final String weatherCondition;

  /// Backward-compatible alias for today's daily rain probability.
  final int? rainProbability;
  final int? dailyRainProbability;
  final int? currentHourRainProbability;

  final DateTime? sunrise;
  final DateTime? sunset;

  const CurrentWeatherModel({
    required this.location,
    required this.latitude,
    required this.longitude,
    this.providerLocation,
    this.timezone,
    this.lastUpdated,
    this.fetchedAt,
    required this.temperature,
    required this.hasTemperature,
    this.feelsLike,
    this.humidity,
    required this.windSpeed,
    this.windDirection,
    this.pressure,
    this.visibility,
    this.uvIndex,
    this.precipitation,
    this.dailyHigh,
    this.dailyLow,
    this.hourlyForecast = const [],
    this.dailyForecast = const [],
    required this.weatherCode,
    required this.weatherCondition,
    this.rainProbability,
    this.dailyRainProbability,
    this.currentHourRainProbability,
    this.sunrise,
    this.sunset,
  });

  factory CurrentWeatherModel.fromJson(Map<String, dynamic> json) {
    final temperature = _toNullableDouble(json['temperature']);

    return CurrentWeatherModel(
      location: json['location']?.toString() ?? 'Unknown location',
      latitude: _toDouble(json['latitude']),
      longitude: _toDouble(json['longitude']),
      providerLocation: _toNullableString(json['provider_location']),
      timezone: _toNullableString(json['timezone']),
      lastUpdated: _toDateTime(json['last_updated']),
      fetchedAt: _toDateTime(json['fetched_at']),
      temperature: temperature ?? 0,
      hasTemperature: temperature != null,
      feelsLike: _toNullableDouble(json['feels_like']),
      humidity: _toNullableInt(json['humidity']),
      windSpeed: _toDouble(json['wind_speed']),
      windDirection: _toNullableString(json['wind_direction']),
      pressure: _toNullableDouble(json['pressure']),
      visibility: _toNullableDouble(json['visibility']),
      uvIndex: _toNullableDouble(json['uv_index']),
      precipitation: _toNullableDouble(json['precipitation']),
      dailyHigh: _toNullableDouble(json['daily_high']),
      dailyLow: _toNullableDouble(json['daily_low']),
      hourlyForecast: _parseHourly(json['hourly_forecast']),
      dailyForecast: _parseDaily(json['daily_forecast']),
      weatherCode: _toNullableInt(json['weather_code']) ?? weatherCodeMissing,
      weatherCondition: json['weather_condition']?.toString() ?? 'Unknown',
      rainProbability: _toNullableInt(
        json['rain_probability'] ?? json['daily_rain_probability'],
      ),
      dailyRainProbability: _toNullableInt(
        json['daily_rain_probability'] ?? json['rain_probability'],
      ),
      currentHourRainProbability: _toNullableInt(
        json['current_hour_rain_probability'],
      ),
      sunrise: _toDateTime(json['sunrise']),
      sunset: _toDateTime(json['sunset']),
    );
  }

  static double _toDouble(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  static double? _toNullableDouble(dynamic value) {
    if (value == null) {
      return null;
    }

    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(value.toString());
  }

  static int? _toNullableInt(dynamic value) {
    if (value == null) {
      return null;
    }

    if (value is num) {
      return value.toInt();
    }

    return int.tryParse(value.toString());
  }

  static DateTime? _toDateTime(dynamic value) {
    if (value == null) {
      return null;
    }

    return DateTime.tryParse(value.toString());
  }

  static String? _toNullableString(dynamic value) {
    if (value == null) {
      return null;
    }

    final text = value.toString().trim();

    return text.isEmpty ? null : text;
  }
}

// ============================================================
// FORECASTS
// ============================================================

class HourlyForecastModel {
  final DateTime time;
  final double temperature;
  final int weatherCode;
  final String weatherCondition;
  final int? rainProbability;

  const HourlyForecastModel({
    required this.time,
    required this.temperature,
    required this.weatherCode,
    required this.weatherCondition,
    this.rainProbability,
  });

  static HourlyForecastModel? tryParse(Map<String, dynamic> json) {
    final time = DateTime.tryParse(json['time']?.toString() ?? '');
    final temperature = CurrentWeatherModel._toNullableDouble(
      json['temperature'],
    );
    final code = CurrentWeatherModel._toNullableInt(json['weather_code']);
    final condition = json['weather_condition']?.toString().trim();

    if (time == null || temperature == null || code == null) {
      return null;
    }

    return HourlyForecastModel(
      time: time,
      temperature: temperature,
      weatherCode: code,
      weatherCondition: condition?.isNotEmpty == true ? condition! : 'Unknown',
      rainProbability: CurrentWeatherModel._toNullableInt(
        json['rain_probability'],
      ),
    );
  }
}

class DailyForecastModel {
  final DateTime date;
  final double minTemperature;
  final double maxTemperature;
  final String weatherCondition;
  final int? rainProbability;
  final int? weatherCode;
  final double? rainfallMm;

  const DailyForecastModel({
    required this.date,
    required this.minTemperature,
    required this.maxTemperature,
    required this.weatherCondition,
    this.rainProbability,
    this.weatherCode,
    this.rainfallMm,
  });

  static DailyForecastModel? tryParse(Map<String, dynamic> json) {
    final date = DateTime.tryParse(json['date']?.toString() ?? '');
    final minTemperature = CurrentWeatherModel._toNullableDouble(
      json['min_temperature'],
    );
    final maxTemperature = CurrentWeatherModel._toNullableDouble(
      json['max_temperature'],
    );
    final condition = json['weather_condition']?.toString().trim();

    if (date == null || minTemperature == null || maxTemperature == null) {
      return null;
    }

    return DailyForecastModel(
      date: date,
      minTemperature: minTemperature,
      maxTemperature: maxTemperature,
      weatherCondition: condition?.isNotEmpty == true ? condition! : 'Unknown',
      rainProbability: CurrentWeatherModel._toNullableInt(
        json['rain_probability'],
      ),
      weatherCode: CurrentWeatherModel._toNullableInt(json['weather_code']),
      rainfallMm: CurrentWeatherModel._toNullableDouble(json['rainfall_mm']),
    );
  }
}

List<HourlyForecastModel> _parseHourly(dynamic value) {
  if (value is! List) {
    return const [];
  }

  final result = <HourlyForecastModel>[];

  for (final item in value) {
    if (item is Map) {
      final parsed = HourlyForecastModel.tryParse(
        Map<String, dynamic>.from(item),
      );

      if (parsed != null) {
        result.add(parsed);
      }
    }
  }

  return result;
}

List<DailyForecastModel> _parseDaily(dynamic value) {
  if (value is! List) {
    return const [];
  }

  final result = <DailyForecastModel>[];

  for (final item in value) {
    if (item is Map) {
      final parsed = DailyForecastModel.tryParse(
        Map<String, dynamic>.from(item),
      );

      if (parsed != null) {
        result.add(parsed);
      }
    }
  }

  return result;
}
