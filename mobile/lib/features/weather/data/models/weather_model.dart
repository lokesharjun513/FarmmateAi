class CurrentWeatherModel {
  final String location;
  final double latitude;
  final double longitude;

  /// Place name reported by the weather provider itself.
  final String? providerLocation;
  final double? providerLatitude;
  final double? providerLongitude;
  final String? providerRegion;
  final String? providerCountry;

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
  final double? windGust;
  final String? windDirection;
  final int? windDegree;
  final double? pressure;
  final double? visibility;
  final double? uvIndex;
  final int? cloudCover;
  final double? dewPoint;
  final double? heatIndex;
  final double? windChill;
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
  final DateTime? moonrise;
  final DateTime? moonset;
  final String? moonPhase;
  final int? moonIllumination;

  const CurrentWeatherModel({
    required this.location,
    required this.latitude,
    required this.longitude,
    this.providerLocation,
    this.providerLatitude,
    this.providerLongitude,
    this.providerRegion,
    this.providerCountry,
    this.timezone,
    this.lastUpdated,
    this.fetchedAt,
    required this.temperature,
    required this.hasTemperature,
    this.feelsLike,
    this.humidity,
    required this.windSpeed,
    this.windGust,
    this.windDirection,
    this.windDegree,
    this.pressure,
    this.visibility,
    this.uvIndex,
    this.cloudCover,
    this.dewPoint,
    this.heatIndex,
    this.windChill,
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
    this.moonrise,
    this.moonset,
    this.moonPhase,
    this.moonIllumination,
  });

  factory CurrentWeatherModel.fromJson(Map<String, dynamic> json) {
    final temperature = _toNullableDouble(json['temperature']);

    return CurrentWeatherModel(
      location: json['location']?.toString() ?? 'Unknown location',
      latitude: _toDouble(json['latitude']),
      longitude: _toDouble(json['longitude']),
      providerLocation: _toNullableString(json['provider_location']),
      providerLatitude: _toNullableDouble(json['provider_latitude']),
      providerLongitude: _toNullableDouble(json['provider_longitude']),
      providerRegion: _toNullableString(json['provider_region']),
      providerCountry: _toNullableString(json['provider_country']),
      timezone: _toNullableString(json['timezone']),
      lastUpdated: _toDateTime(json['last_updated']),
      fetchedAt: _toDateTime(json['fetched_at']),
      temperature: temperature ?? 0,
      hasTemperature: temperature != null,
      feelsLike: _toNullableDouble(json['feels_like']),
      humidity: _toNullableInt(json['humidity']),
      windSpeed: _toDouble(json['wind_speed']),
      windGust: _toNullableDouble(json['wind_gust']),
      windDirection: _toNullableString(json['wind_direction']),
      windDegree: _toNullableInt(json['wind_degree']),
      pressure: _toNullableDouble(json['pressure']),
      visibility: _toNullableDouble(json['visibility']),
      uvIndex: _toNullableDouble(json['uv_index']),
      cloudCover: _toNullableInt(json['cloud_cover']),
      dewPoint: _toNullableDouble(json['dew_point']),
      heatIndex: _toNullableDouble(json['heat_index']),
      windChill: _toNullableDouble(json['wind_chill']),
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
      moonrise: _toDateTime(json['moonrise']),
      moonset: _toDateTime(json['moonset']),
      moonPhase: _toNullableString(json['moon_phase']),
      moonIllumination: _toNullableInt(json['moon_illumination']),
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
  final int? weatherCode;
  final String weatherCondition;
  final int? rainProbability;
  final double? rainfallMm;
  final int? humidity;
  final double? windSpeed;
  final double? windGust;
  final String? windDirection;
  final int? windDegree;

  const HourlyForecastModel({
    required this.time,
    required this.temperature,
    this.weatherCode,
    required this.weatherCondition,
    this.rainProbability,
    this.rainfallMm,
    this.humidity,
    this.windSpeed,
    this.windGust,
    this.windDirection,
    this.windDegree,
  });

  static HourlyForecastModel? tryParse(Map<String, dynamic> json) {
    final time = DateTime.tryParse(json['time']?.toString() ?? '');
    final temperature = CurrentWeatherModel._toNullableDouble(
      json['temperature'],
    );
    final code = CurrentWeatherModel._toNullableInt(json['weather_code']);
    final condition = json['weather_condition']?.toString().trim();

    if (time == null || temperature == null) {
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
      rainfallMm: CurrentWeatherModel._toNullableDouble(json['rainfall_mm']),
      humidity: CurrentWeatherModel._toNullableInt(json['humidity']),
      windSpeed: CurrentWeatherModel._toNullableDouble(json['wind_speed']),
      windGust: CurrentWeatherModel._toNullableDouble(json['wind_gust']),
      windDirection: CurrentWeatherModel._toNullableString(
        json['wind_direction'],
      ),
      windDegree: CurrentWeatherModel._toNullableInt(json['wind_degree']),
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
  final double? averageTemperature;
  final int? averageHumidity;
  final bool? willItRain;
  final DateTime? sunrise;
  final DateTime? sunset;
  final DateTime? moonrise;
  final DateTime? moonset;
  final String? moonPhase;
  final int? moonIllumination;

  const DailyForecastModel({
    required this.date,
    required this.minTemperature,
    required this.maxTemperature,
    required this.weatherCondition,
    this.rainProbability,
    this.weatherCode,
    this.rainfallMm,
    this.averageTemperature,
    this.averageHumidity,
    this.willItRain,
    this.sunrise,
    this.sunset,
    this.moonrise,
    this.moonset,
    this.moonPhase,
    this.moonIllumination,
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
      averageTemperature: CurrentWeatherModel._toNullableDouble(
        json['average_temperature'],
      ),
      averageHumidity: CurrentWeatherModel._toNullableInt(
        json['average_humidity'],
      ),
      willItRain: json['will_it_rain'] is bool
          ? json['will_it_rain'] as bool
          : null,
      sunrise: CurrentWeatherModel._toDateTime(json['sunrise']),
      sunset: CurrentWeatherModel._toDateTime(json['sunset']),
      moonrise: CurrentWeatherModel._toDateTime(json['moonrise']),
      moonset: CurrentWeatherModel._toDateTime(json['moonset']),
      moonPhase: CurrentWeatherModel._toNullableString(json['moon_phase']),
      moonIllumination: CurrentWeatherModel._toNullableInt(
        json['moon_illumination'],
      ),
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
