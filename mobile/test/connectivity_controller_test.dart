import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/connectivity/connectivity_controller.dart';
import 'package:mobile/core/connectivity/connectivity_probe.dart';

class _FakeProbe implements ConnectivityProbe {
  int calls = 0;
  Future<ConnectivityState> Function() handler = () async =>
      ConnectivityState.ready;

  @override
  Future<ConnectivityState> probe() {
    calls++;
    return handler();
  }
}

class _ManualDelay {
  final waits = <Duration>[];
  final pending = <Completer<void>>[];

  Future<void> call(Duration duration) {
    waits.add(duration);
    final completer = Completer<void>();
    pending.add(completer);
    return completer.future;
  }

  void completeNext() {
    final completer = pending.removeAt(0);
    if (!completer.isCompleted) completer.complete();
  }

  void completeAll() {
    for (final completer in pending) {
      if (!completer.isCompleted) completer.complete();
    }
    pending.clear();
  }
}

Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

DioException _responseError(int status) {
  final options = RequestOptions(path: '/api/v1/example');
  return DioException(
    requestOptions: options,
    response: Response<void>(requestOptions: options, statusCode: status),
    type: DioExceptionType.badResponse,
  );
}

DioException _socketError(DioExceptionType type, Object inner) {
  return DioException(
    requestOptions: RequestOptions(path: '/api/v1/example'),
    error: inner,
    type: type,
  );
}

void main() {
  group('public health probe', () {
    Future<ConnectivityState> check(
      int status,
      Object data, [
      int? readyStatus,
      Object? readyData,
    ]) {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final ready = options.path.endsWith('/health/ready');
            return handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                statusCode: ready ? (readyStatus ?? status) : status,
                data: ready ? (readyData ?? data) : data,
              ),
            );
          },
        ),
      );
      return BackendConnectivityProbe(dio: dio).probe();
    }

    test('captive portal or proxy cannot unlock the application', () async {
      expect(
        await check(200, '<html>Sign in</html>'),
        ConnectivityState.serviceUnreachable,
      );
      expect(await check(302, ''), ConnectivityState.serviceUnreachable);
      expect(await check(503, ''), ConnectivityState.backendUnavailable);
      expect(
        await check(200, {'status': 'healthy'}, 200, {'status': 'ready'}),
        ConnectivityState.ready,
      );
      expect(
        await check(200, {'status': 'healthy'}, 503, {'status': 'not_ready'}),
        ConnectivityState.backendUnavailable,
      );
    });
  });

  group('ConnectivityFailureClassifier', () {
    test('HTTP responses prove reachability, including auth errors', () {
      expect(
        ConnectivityFailureClassifier.classify(_responseError(401)),
        ConnectivityState.ready,
      );
      expect(
        ConnectivityFailureClassifier.classify(_responseError(422)),
        ConnectivityState.ready,
      );
      expect(
        ConnectivityFailureClassifier.classify(_responseError(404)),
        ConnectivityState.ready,
      );
    });

    test('server errors and timeouts are service problems, not offline', () {
      expect(
        ConnectivityFailureClassifier.classify(_responseError(503)),
        ConnectivityState.backendUnavailable,
      );
      expect(
        ConnectivityFailureClassifier.classify(
          _socketError(
            DioExceptionType.connectionTimeout,
            TimeoutException('slow'),
          ),
        ),
        ConnectivityState.serviceUnreachable,
      );
      expect(
        ConnectivityFailureClassifier.classify(
          _socketError(
            DioExceptionType.connectionError,
            const SocketException('Connection refused'),
          ),
        ),
        ConnectivityState.serviceUnreachable,
      );
    });

    test('only socket-level evidence downgrades to noNetwork', () {
      expect(
        ConnectivityFailureClassifier.classify(
          _socketError(
            DioExceptionType.connectionError,
            const SocketException('Failed host lookup: farmate-ai-api'),
          ),
        ),
        ConnectivityState.noNetwork,
      );
      expect(
        ConnectivityFailureClassifier.classify(
          _socketError(
            DioExceptionType.unknown,
            const SocketException('Network is unreachable'),
          ),
        ),
        ConnectivityState.noNetwork,
      );
    });

    test('cancellation is not a connectivity state', () {
      expect(
        ConnectivityFailureClassifier.classify(
          DioException(
            requestOptions: RequestOptions(path: '/'),
            type: DioExceptionType.cancel,
          ),
        ),
        isNull,
      );
    });
  });

  group('ConnectivityController', () {
    test(
      'starts checking and becomes ready after a successful probe',
      () async {
        final probe = _FakeProbe();
        final controller = ConnectivityController(
          probe: probe,
          delay: (_) async {},
        );
        addTearDown(controller.dispose);

        expect(controller.state, ConnectivityState.checking);

        await controller.checkNow();

        expect(controller.state, ConnectivityState.ready);
        expect(controller.isReady, isTrue);
        expect(probe.calls, 1);
      },
    );

    testWidgets('idle foreground detects loss and pauses in background', (
      tester,
    ) async {
      final probe = _FakeProbe();
      final controller = ConnectivityController(probe: probe)..start();
      addTearDown(controller.dispose);
      await tester.pump();
      expect(controller.isReady, isTrue);
      probe.handler = () async => ConnectivityState.noNetwork;
      await tester.pump(const Duration(seconds: 30));
      expect(controller.state, ConnectivityState.noNetwork);
      controller.setForeground(false);
      await tester.pump(const Duration(minutes: 1));
      expect(probe.calls, 2);
      probe.handler = () async => ConnectivityState.ready;
      controller.setForeground(true);
      await tester.pump(const Duration(seconds: 1));
      expect(controller.isReady, isTrue);
      controller.setForeground(false);
      await tester.pump(const Duration(minutes: 1));
      expect(probe.calls, 3);
    });

    test('concurrent checks are deduplicated', () async {
      final probe = _FakeProbe();
      final response = Completer<ConnectivityState>();
      probe.handler = () => response.future;

      final controller = ConnectivityController(
        probe: probe,
        delay: (_) async {},
      );
      addTearDown(controller.dispose);

      final first = controller.checkNow();
      final second = controller.checkNow();

      expect(probe.calls, 1);
      // The first check never flashes a problem state before a result.
      expect(controller.state, ConnectivityState.checking);

      response.complete(ConnectivityState.ready);
      await Future.wait([first, second]);

      expect(controller.state, ConnectivityState.ready);
    });

    test('a throwing probe degrades to serviceUnreachable', () async {
      final probe = _FakeProbe()
        ..handler = () => Future.error(StateError('boom'));
      final controller = ConnectivityController(
        probe: probe,
        delay: (_) async {},
      );
      addTearDown(controller.dispose);

      final state = await controller.checkNow();

      expect(state, ConnectivityState.serviceUnreachable);
      expect(controller.lastProblem, ConnectivityState.serviceUnreachable);
    });

    test('automatic retries use bounded exponential backoff', () async {
      final probe = _FakeProbe()
        ..handler = () async => ConnectivityState.noNetwork;
      final delay = _ManualDelay();
      final controller = ConnectivityController(
        probe: probe,
        delay: delay.call,
        debounce: Duration.zero,
      );
      addTearDown(controller.dispose);

      await controller.checkNow();
      expect(delay.waits, [const Duration(seconds: 2)]);

      delay.completeNext();
      await _settle();
      expect(delay.waits, [
        const Duration(seconds: 2),
        const Duration(seconds: 4),
      ]);

      delay.completeNext();
      await _settle();
      expect(delay.waits.last, const Duration(seconds: 8));

      // Drive well past the cap.
      for (var i = 0; i < 8; i++) {
        delay.completeNext();
        await _settle();
      }

      expect(
        delay.waits.every((wait) => wait <= const Duration(seconds: 30)),
        isTrue,
      );
      expect(delay.waits.last, const Duration(seconds: 30));
    });

    test('a successful reconnect resets the backoff', () async {
      final probe = _FakeProbe();
      var attempt = 0;
      probe.handler = () async {
        attempt++;
        return attempt == 1
            ? ConnectivityState.noNetwork
            : ConnectivityState.ready;
      };
      final delay = _ManualDelay();
      final controller = ConnectivityController(
        probe: probe,
        delay: delay.call,
      );
      addTearDown(controller.dispose);

      await controller.checkNow();
      expect(controller.retryAttempt, 1);

      delay.completeNext();
      await _settle();

      expect(controller.state, ConnectivityState.ready);
      expect(controller.retryAttempt, 0);
      expect(controller.nextRetryAt, isNull);
    });

    test('manual Try Again supersedes a scheduled retry', () async {
      final probe = _FakeProbe()
        ..handler = () async => ConnectivityState.noNetwork;
      final delay = _ManualDelay();
      final controller = ConnectivityController(
        probe: probe,
        delay: delay.call,
      );
      addTearDown(controller.dispose);

      await controller.checkNow();
      expect(probe.calls, 1);

      probe.handler = () async => ConnectivityState.ready;
      await controller.checkNow();

      expect(controller.state, ConnectivityState.ready);

      // The superseded retry must not run a second probe.
      delay.completeAll();
      await _settle();

      expect(probe.calls, 2);
    });

    test('bursty failure events coalesce into one confirming check', () async {
      final probe = _FakeProbe();
      final controller = ConnectivityController(
        probe: probe,
        delay: (_) async {},
      );
      addTearDown(controller.dispose);

      await controller.checkNow();
      expect(probe.calls, 1);

      for (var i = 0; i < 5; i++) {
        controller.reportRequestFailure(
          _socketError(
            DioExceptionType.connectionError,
            const SocketException('Failed host lookup'),
          ),
        );
      }

      await _settle();

      expect(probe.calls, 2);
    });

    test(
      'auth and validation responses never become global failures',
      () async {
        final probe = _FakeProbe();
        final controller = ConnectivityController(
          probe: probe,
          delay: (_) async {},
        );
        addTearDown(controller.dispose);

        await controller.checkNow();

        controller.reportRequestFailure(_responseError(401));
        controller.reportRequestFailure(_responseError(422));

        await _settle();

        expect(controller.state, ConnectivityState.ready);
        expect(probe.calls, 1);
      },
    );

    test('a successful request marks the backend ready again', () async {
      final probe = _FakeProbe()
        ..handler = () async => ConnectivityState.noNetwork;
      final controller = ConnectivityController(
        probe: probe,
        delay: (_) async {},
      );
      addTearDown(controller.dispose);

      await controller.checkNow();
      expect(controller.state, ConnectivityState.noNetwork);

      controller.reportRequestSuccess();
      expect(controller.state, ConnectivityState.ready);
    });

    test('dispose stops pending reconnect work', () async {
      final probe = _FakeProbe()
        ..handler = () async => ConnectivityState.noNetwork;
      final delay = _ManualDelay();
      final controller = ConnectivityController(
        probe: probe,
        delay: delay.call,
      );

      await controller.checkNow();
      controller.dispose();
      delay.completeAll();
      await _settle();

      expect(probe.calls, 1);
    });

    test('background stops automatic probes until resumed', () async {
      final probe = _FakeProbe()
        ..handler = () async => ConnectivityState.noNetwork;
      final delay = _ManualDelay();
      final controller = ConnectivityController(
        probe: probe,
        delay: delay.call,
      );
      addTearDown(controller.dispose);

      await controller.checkNow();
      controller.setForeground(false);
      delay.completeAll();
      await _settle();

      expect(probe.calls, 1);

      controller.setForeground(true);
      await _settle();
      // Resume schedules a debounced check (zero debounce in the injected delay).
      expect(delay.waits, isNotEmpty);
    });
  });
}
