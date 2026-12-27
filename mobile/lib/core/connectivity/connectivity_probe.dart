import 'package:dio/dio.dart';

import '../config/api_config.dart';

/// Centralized connection state for the online-first app.
///
/// [noNetwork] is the only state that claims the device has no usable
/// network. [serviceUnreachable] and [backendUnavailable] mean the FarmMate
/// service could not be confirmed, which is never proof that the device is
/// offline.
enum ConnectivityState {
  /// A check is in progress and no result is known yet.
  checking,

  /// The request failed before reaching any server and the failure looks
  /// like a device/network problem (DNS, unreachable network).
  noNetwork,

  /// A network path exists but the FarmMate service did not answer
  /// (timeout, connection refused, TLS problem).
  serviceUnreachable,

  /// The service answered but reported that it is not healthy/ready.
  backendUnavailable,

  /// The FarmMate backend answered successfully.
  ready,

  /// A problem was reported and a confirming check is running.
  reconnecting;

  bool get isReady => this == ConnectivityState.ready;

  bool get isProblem =>
      this == ConnectivityState.noNetwork ||
      this == ConnectivityState.serviceUnreachable ||
      this == ConnectivityState.backendUnavailable;
}

/// One connectivity probe. Implementations must be bounded by a timeout.
abstract class ConnectivityProbe {
  Future<ConnectivityState> probe();
}

/// Probes the configured FarmMate backend's lightweight health endpoint.
///
/// There is deliberately no third-party website probe: only the configured
/// backend can prove that this app's service is reachable.
class BackendConnectivityProbe implements ConnectivityProbe {
  BackendConnectivityProbe({
    Dio? dio,
    String? healthUrl,
    String? readyUrl,
    this.timeout = const Duration(seconds: 5),
  }) : _healthUrl = healthUrl ?? ApiConfig.healthUrl,
       _readyUrl = readyUrl ?? ApiConfig.readyUrl,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: timeout,
               sendTimeout: timeout,
               receiveTimeout: timeout,
               headers: const {'Accept': 'application/json'},
             ),
           );

  final Dio _dio;
  final String _healthUrl;
  final String _readyUrl;
  final Duration timeout;

  @override
  Future<ConnectivityState> probe() async {
    try {
      final liveness = await _get(_healthUrl);
      final status = liveness.statusCode ?? 0;
      final data = liveness.data;

      // Captive portals and warming reverse proxies can return a 200 HTML
      // page. Only the API's public liveness contract continues to readiness.
      if (status != 200 || data is! Map || data['status'] != 'healthy') {
        return status >= 500
            ? ConnectivityState.backendUnavailable
            : ConnectivityState.serviceUnreachable;
      }

      // A process can be alive while its database is still connecting after a
      // cold start. Only a ready /health/ready unlocks the application.
      final readiness = await _get(_readyUrl);
      final readyStatus = readiness.statusCode ?? 0;
      final readyData = readiness.data;
      if (readyStatus == 200 &&
          readyData is Map &&
          readyData['status'] == 'ready') {
        return ConnectivityState.ready;
      }
      return readyStatus >= 500
          ? ConnectivityState.backendUnavailable
          : ConnectivityState.serviceUnreachable;
    } on DioException catch (error) {
      return ConnectivityFailureClassifier.classify(error) ??
          ConnectivityState.serviceUnreachable;
    } catch (_) {
      return ConnectivityState.serviceUnreachable;
    }
  }

  Future<Response<dynamic>> _get(String url) => _dio
      .get<dynamic>(
        url,
        options: Options(
          sendTimeout: timeout,
          receiveTimeout: timeout,
          followRedirects: false,
          validateStatus: (status) => status != null,
        ),
      )
      .timeout(timeout);
}

/// Pure classification of transport failures.
///
/// Heuristics are deliberately conservative: an HTTP response always proves
/// reachability, and only socket-level evidence downgrades to [noNetwork].
class ConnectivityFailureClassifier {
  ConnectivityFailureClassifier._();

  static ConnectivityState? classify(Object error) {
    if (error is! DioException) {
      final text = error.toString().toLowerCase();
      if (text.contains('socketexception') ||
          text.contains('failed host lookup') ||
          text.contains('network is unreachable')) {
        return _fromTransportText(text);
      }
      return null;
    }

    final response = error.response;

    if (response != null) {
      final status = response.statusCode ?? 0;
      if (status >= 500) return ConnectivityState.backendUnavailable;
      // 401/403/404/422 all prove the backend is reachable.
      return ConnectivityState.ready;
    }

    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return ConnectivityState.serviceUnreachable;
      case DioExceptionType.connectionError:
        return _fromTransportText(_describe(error.error));
      case DioExceptionType.badCertificate:
        return ConnectivityState.serviceUnreachable;
      case DioExceptionType.badResponse:
        return ConnectivityState.backendUnavailable;
      case DioExceptionType.unknown:
        return _fromTransportText(_describe(error.error));
      case DioExceptionType.cancel:
        return null;
    }
  }

  static String _describe(Object? error) {
    return error?.toString().toLowerCase() ?? '';
  }

  static ConnectivityState _fromTransportText(String text) {
    if (text.contains('connection refused') ||
        text.contains('connection reset') ||
        text.contains('timed out') ||
        text.contains('timeout') ||
        text.contains('broken pipe')) {
      return ConnectivityState.serviceUnreachable;
    }

    // "Failed host lookup", "Network is unreachable", "No route to host",
    // "nodename nor servname" and similar socket failures.
    return ConnectivityState.noNetwork;
  }
}
