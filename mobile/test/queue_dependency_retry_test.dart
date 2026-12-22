import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/tasks/data/queue_dependency_graph.dart';
import 'package:mobile/features/tasks/data/retry_policy.dart';

void main() {
  group('QueueDependencyGraph', () {
    test('detects direct cycles', () {
      expect(
        QueueDependencyGraph.cyclicOperationIds({
          'a': ['b'],
          'b': ['a'],
          'c': [],
        }),
        {'a', 'b'},
      );
    });

    test('detects multi-operation cycles', () {
      expect(
        QueueDependencyGraph.cyclicOperationIds({
          'a': ['b'],
          'b': ['c'],
          'c': ['a'],
          'd': ['a'],
          'e': [],
        }),
        {'a', 'b', 'c'},
      );
    });

    test('detects self-cycles', () {
      expect(
        QueueDependencyGraph.cyclicOperationIds({
          'a': ['a'],
        }),
        {'a'},
      );
    });

    test('acyclic graphs have no cycles', () {
      expect(
        QueueDependencyGraph.cyclicOperationIds({
          'a': [],
          'b': ['a'],
          'c': ['a', 'b'],
        }),
        isEmpty,
      );
    });

    test('reports missing dependency references', () {
      final missing = QueueDependencyGraph.missingDependencies(
        {
          'a': ['b', 'gone'],
          'b': [],
        },
        knownIds: {'a', 'b'},
      );

      expect(missing, {'gone'});
    });
  });

  group('RetryPolicy', () {
    test('exponential ceilings grow and cap at five minutes', () {
      expect(RetryPolicy.exponentialCeiling(1), 2);
      expect(RetryPolicy.exponentialCeiling(2), 4);
      expect(RetryPolicy.exponentialCeiling(3), 8);
      expect(RetryPolicy.exponentialCeiling(8), 256);
      expect(RetryPolicy.exponentialCeiling(9), 300);
      expect(RetryPolicy.exponentialCeiling(20), 300);
    });

    test('full jitter stays within bounds', () {
      for (var attempt = 1; attempt <= 8; attempt++) {
        final ceiling = RetryPolicy.exponentialCeiling(attempt);
        expect(RetryPolicy.delaySeconds(attempt: attempt, jitterRoll: 0), 1);
        expect(
          RetryPolicy.delaySeconds(attempt: attempt, jitterRoll: ceiling - 1),
          ceiling,
        );
      }
    });

    test('server Retry-After is never shortened by the cap', () {
      expect(
        RetryPolicy.delaySeconds(
          attempt: 1,
          jitterRoll: 0,
          serverDelay: const Duration(minutes: 10),
        ),
        600,
      );
      expect(
        RetryPolicy.delaySeconds(
          attempt: 8,
          jitterRoll: 0,
          serverDelay: const Duration(seconds: 1),
        ),
        1,
      );
    });

    test('maximum automatic attempts is bounded', () {
      expect(RetryPolicy.maxAttempts, 8);
    });
  });
}
