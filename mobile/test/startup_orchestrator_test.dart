import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/connectivity/connection_experience_controller.dart';
import 'package:mobile/core/connectivity/connectivity_controller.dart';
import 'package:mobile/core/connectivity/connectivity_probe.dart';
import 'package:mobile/core/connectivity/startup_orchestrator.dart';

class _Probe implements ConnectivityProbe {
  Future<ConnectivityState> Function() handler = () async =>
      ConnectivityState.serviceUnreachable;
  int calls = 0;

  @override
  Future<ConnectivityState> probe() {
    calls++;
    return handler();
  }
}

class _Scheduler {
  final waits = <Duration>[];
  final _pending = <({Duration wait, Completer<void> done})>[];
  DateTime now = DateTime.utc(2026);

  Future<void> call(Duration duration) {
    waits.add(duration);
    final done = Completer<void>();
    _pending.add((wait: duration, done: done));
    return done.future;
  }

  Future<void> flushOne() async {
    if (_pending.isEmpty) {
      throw StateError('No pending scheduled work');
    }
    final next = _pending.removeAt(0);
    now = now.add(next.wait);
    if (!next.done.isCompleted) next.done.complete();
    for (var i = 0; i < 24; i++) {
      await null;
    }
  }
}

class _Harness {
  _Harness({this.readyInitially = false})
    : probe = _Probe(),
      permissions = Completer<void>() {
    probe.handler = () async => readyInitially
        ? ConnectivityState.ready
        : ConnectivityState.serviceUnreachable;
    controller = ConnectivityController(
      probe: probe,
      autoRetry: false,
      delay: (_) async {},
    );
    experience = ConnectionExperienceController(
      connectivity: controller,
      delay: retryScheduler.call,
      now: () => retryScheduler.now,
    );
    orchestrator = StartupOrchestrator(
      connectivity: controller,
      experience: experience,
      permissionsReady: permissions.future,
      delay: transitionScheduler.call,
    );
  }

  final bool readyInitially;
  final _Probe probe;
  final _Scheduler retryScheduler = _Scheduler();
  final _Scheduler transitionScheduler = _Scheduler();
  final Completer<void> permissions;
  late final ConnectivityController controller;
  late final ConnectionExperienceController experience;
  late final StartupOrchestrator orchestrator;

  Future<void> start() async {
    await controller.checkNow();
    experience.start();
    orchestrator.start();
    if (!controller.isReady) orchestrator.markConnectionScreenVisible();
    await _settle();
  }

  Future<void> finishPermissions() async {
    if (!permissions.isCompleted) permissions.complete();
    await _settle();
  }

  Future<void> setReady() async {
    probe.handler = () async => ConnectivityState.ready;
    await controller.checkNow();
    await _settle();
  }

  Future<void> _settle() async {
    for (var i = 0; i < 24; i++) {
      await null;
    }
  }

  void dispose() {
    orchestrator.dispose();
    experience.dispose();
    controller.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('animation does not start while permissions are pending', () async {
    final h = _Harness();
    addTearDown(h.dispose);
    await h.start();

    expect(h.orchestrator.allowStory, isFalse);
    expect(h.orchestrator.phase, StartupPhase.handlingPermissions);
  });

  test('denied optional permissions still allow the story to start', () async {
    final h = _Harness();
    addTearDown(h.dispose);
    await h.start();
    await h.finishPermissions();

    expect(h.orchestrator.allowStory, isTrue);
    expect(h.orchestrator.phase, StartupPhase.connecting);
  });

  test('backend ready before permissions finishes skips the story', () async {
    final h = _Harness();
    addTearDown(h.dispose);
    await h.start();
    await h.setReady();
    expect(h.orchestrator.allowStory, isFalse);

    await h.finishPermissions();
    expect(h.orchestrator.showFinalSuccessScene, isTrue);
    expect(h.orchestrator.shouldNavigate, isFalse);

    await h.transitionScheduler.flushOne(); // 280ms transition
    await h.transitionScheduler.flushOne(); // 1.5s hold
    expect(h.orchestrator.shouldNavigate, isTrue);
    expect(h.orchestrator.phase, StartupPhase.navigating);
  });

  test(
    'backend ready halfway through the story shows final scene once',
    () async {
      final h = _Harness();
      addTearDown(h.dispose);
      await h.start();
      await h.finishPermissions();
      expect(h.orchestrator.allowStory, isTrue);

      await h.setReady();
      expect(h.orchestrator.showFinalSuccessScene, isTrue);
      expect(h.orchestrator.shouldNavigate, isFalse);

      await h.transitionScheduler.flushOne();
      await h.transitionScheduler.flushOne();
      expect(h.orchestrator.shouldNavigate, isTrue);

      // Late duplicate readiness notifications must not navigate twice.
      final waitsBefore = h.transitionScheduler.waits.length;
      await h.setReady();
      expect(h.transitionScheduler.waits.length, waitsBefore);
    },
  );

  test(
    'extended unavailability enters connectionUnavailable and retry resets',
    () async {
      final h = _Harness();
      addTearDown(h.dispose);
      await h.start();
      await h.finishPermissions();

      while (h.orchestrator.phase != StartupPhase.connectionUnavailable) {
        await h.retryScheduler.flushOne();
      }
      expect(h.orchestrator.allowStory, isFalse);

      h.probe.handler = () async => ConnectivityState.ready;
      await h.orchestrator.retry();
      expect(h.orchestrator.phase, StartupPhase.showingFinalSuccessScene);
    },
  );

  test(
    'normal launch with ready backend navigates without artificial delay',
    () async {
      final h = _Harness(readyInitially: true);
      addTearDown(h.dispose);
      await h.start();
      await h.finishPermissions();

      expect(h.orchestrator.shouldNavigate, isTrue);
      expect(h.orchestrator.showFinalSuccessScene, isFalse);
      expect(h.transitionScheduler.waits, isEmpty);
    },
  );

  test('reduced motion skips the success hold delay', () async {
    final h = _Harness();
    addTearDown(h.dispose);
    h.orchestrator.setReducedMotion(true);
    await h.start();
    await h.setReady();
    await h.finishPermissions();

    expect(h.orchestrator.showFinalSuccessScene, isTrue);
    await h.transitionScheduler.flushOne(); // 280ms transition
    expect(h.transitionScheduler.waits.last, Duration.zero);
    await h.transitionScheduler.flushOne(); // zero-duration hold
    expect(h.orchestrator.shouldNavigate, isTrue);
  });
}
