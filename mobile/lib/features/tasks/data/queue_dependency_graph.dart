/// Pure dependency-graph checks for the offline mutation queue.
class QueueDependencyGraph {
  QueueDependencyGraph._();

  /// Operation ids that participate in a cycle (including self-cycles).
  static Set<String> cyclicOperationIds(
    Map<String, Iterable<String>> dependencies,
  ) {
    final state = <String, int>{}; // 0 unvisited, 1 visiting, 2 done
    final cyclic = <String>{};
    final stack = <String>[];

    void visit(String id) {
      final current = state[id] ?? 0;
      if (current == 2) return;
      if (current == 1) {
        final start = stack.indexOf(id);
        if (start >= 0) cyclic.addAll(stack.sublist(start));
        cyclic.add(id);
        return;
      }

      state[id] = 1;
      stack.add(id);
      for (final dependency in dependencies[id] ?? const <String>[]) {
        visit(dependency);
      }
      stack.removeLast();
      state[id] = 2;
    }

    for (final id in dependencies.keys) {
      visit(id);
    }
    return cyclic;
  }

  /// Dependency ids referenced by an operation but absent from the queue.
  static Set<String> missingDependencies(
    Map<String, Iterable<String>> dependencies, {
    required Set<String> knownIds,
  }) {
    return {
      for (final entry in dependencies.entries)
        for (final dependency in entry.value)
          if (!knownIds.contains(dependency)) dependency,
    };
  }
}
