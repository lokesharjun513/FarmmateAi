import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../../core/network/api_client.dart';
import '../../data/models/weather_model.dart';

class WeatherRepository {
  final ApiClient _apiClient;

  WeatherRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) async {
    try {
      const endpoint = '/weather/current';

      if (kDebugMode) {
        debugPrint('[weather-repo] GET $endpoint '
            'baseUrl=${_apiClient.dio.options.baseUrl} '
            'lat=$latitude lon=$longitude location=$location');
      }

      final response = await _apiClient.dio.get(
        endpoint,
        queryParameters: {
          'latitude': latitude,
          'longitude': longitude,
          'location': location,
        },
      );

      final responseData = response.data;

      if (responseData is! Map<String, dynamic>) {
        if (kDebugMode) {
          debugPrint('[weather-repo] invalid body type: '
              '${responseData.runtimeType}');
        }

        throw Exception('Invalid weather response.');
      }

      if (kDebugMode) {
        debugPrint('[weather-repo] status=${response.statusCode} '
            'success=${responseData['success']}');
      }

      final data = responseData['data'];

      if (data is! Map<String, dynamic>) {
        final message =
            responseData['message']?.toString() ?? 'Weather data is unavailable.';

        if (kDebugMode) {
          debugPrint('[weather-repo] missing data envelope: $message');
        }

        throw Exception(message);
      }

      final CurrentWeatherModel weather;
      try {
        weather = CurrentWeatherModel.fromJson(data);
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[weather-repo] json parse failure: $e');
        }

        rethrow;
      }

      if (!weather.hasTemperature) {
        if (kDebugMode) {
          debugPrint('[weather-repo] temperature missing in payload');
        }

        throw Exception('Current weather is unavailable right now.');
      }

      return weather;
    } on DioException catch (e) {
      final responseData = e.response?.data;

      if (responseData is Map<String, dynamic>) {
        final message = responseData['message']?.toString();

        if (message != null && message.isNotEmpty) {
          if (kDebugMode) {
            debugPrint('[weather-repo] request failed: $message');
          }

          throw Exception(message);
        }
      }

      if (kDebugMode) {
        debugPrint('[weather-repo] request failed: ${e.message}');
      }

      throw Exception(e.message ?? 'Unable to load current weather.');
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[weather-repo] unexpected error: $e');
      }

      if (e is Exception) {
        rethrow;
      }

      throw Exception('Unable to load current weather.');
    }
  }
}
