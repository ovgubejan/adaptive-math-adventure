/// Serializes session finalization with destructive family operations.
class ChildDataGate {
  Future<void> _tail = Future.value();
  int generation = 0;

  Future<T> run<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return result;
  }

  Future<T> invalidateAndRun<T>(Future<T> Function() operation) {
    generation++;
    return run(operation);
  }
}
