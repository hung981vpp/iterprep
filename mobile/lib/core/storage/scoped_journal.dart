import 'dart:async';

/// Same-isolate coordination; callers keep stable namespaces and result types per key.
class ScopedJournal {
  const ScopedJournal(this.key);
  final String key;
  static final _updates = <String, Future<void>>{};
  static final _flights =
      <String, ({String identity, Future<dynamic> future})>{};
  Future<T> serialized<T>(Future<T> Function() action) async {
    final previous = _updates[key], done = Completer<void>();
    _updates[key] = done.future;
    try {
      if (previous != null) await previous;
      return await action();
    } finally {
      done.complete();
      if (identical(_updates[key], done.future)) _updates.remove(key);
    }
  }

  Future<T> singleFlight<T>(String identity, Future<T> Function() action) {
    final previous = _flights[key];
    if (previous != null) {
      if (previous.identity == identity) return previous.future as Future<T>;
      return previous.future
          .then<void>((_) {}, onError: (Object _, StackTrace _) {})
          .then((_) => singleFlight<T>(identity, action));
    }
    final future = Future<T>.sync(action);
    _flights[key] = (identity: identity, future: future);
    void remove() {
      if (identical(_flights[key]?.future, future)) _flights.remove(key);
    }

    unawaited(
      future.then<void>(
        (_) => remove(),
        onError: (Object _, StackTrace _) => remove(),
      ),
    );
    return future;
  }
}
