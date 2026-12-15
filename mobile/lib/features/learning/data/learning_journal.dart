import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/learning_plan.dart';

/// Identity/replay metadata only. Server reads remain authoritative.
class LearningJournal {
  LearningJournal(this.preferences, this.userId);
  final SharedPreferences preferences;
  final String userId;
  static final _updates = <String, Future<void>>{};
  static final _flights =
      <String, ({LearningMutation operation, Future<void> future})>{};

  Future<T> _serialized<T>(String goal, Future<T> Function() action) async {
    final key = _key(goal), previous = _updates[_key(goal)];
    final done = Completer<void>();
    _updates[key] = done.future;
    try {
      if (previous != null) await previous;
      return await action();
    } finally {
      done.complete();
      if (identical(_updates[key], done.future)) _updates.remove(key);
    }
  }

  /// Controllers/repositories rebuilt in this isolate share the same in-flight call.
  Future<void> singleFlight(
    String goal,
    LearningMutation operation,
    Future<void> Function() action,
  ) {
    final key = _key(goal), previous = _flights[_key(goal)];
    if (previous != null) {
      if (previous.operation.sameAs(operation)) return previous.future;
      return previous.future
          .then<void>((_) {}, onError: (Object _, StackTrace _) {})
          .then((_) => singleFlight(goal, operation, action));
    }
    final future = Future<void>.sync(action);
    _flights[key] = (operation: operation, future: future);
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

  String _key(String goal) => 'iterprep.learning.v1.$userId.$goal';
  static String id(dynamic value) {
    if (value is! String ||
        !RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
        ).hasMatch(value)) {
      throw const FormatException('Invalid saved identity');
    }
    return value;
  }

  Future<LearningCheckpoint> read(String goal) =>
      _serialized(goal, () => _read(goal));

  Future<LearningCheckpoint> _read(String goal) async {
    await preferences.reload();
    final raw = preferences.getString(_key(goal));
    if (raw == null) return const LearningCheckpoint();
    final data = jsonDecode(raw) as Map;
    if (data['version'] != 1) {
      throw const FormatException('Unsupported checkpoint');
    }
    final op = data['pending'] as Map?;
    final pending = op == null
        ? null
        : LearningMutation(
            LearningCommand.values.byName(op['command'] as String),
            id(op['target']),
            id(op['key']),
            assessmentId: op['assessment_id'] == null
                ? null
                : id(op['assessment_id']),
          );
    if (pending?.command == LearningCommand.generate &&
        pending!.target != goal) {
      throw const FormatException('Checkpoint goal mismatch');
    }
    final revision = data['revision'] as int? ?? 0;
    if (revision < 0) throw const FormatException('Invalid revision');
    final attempts = data['attempts'] as int? ?? 0;
    if (attempts < 0 || attempts > 3) {
      throw const FormatException('Invalid attempt count');
    }
    if (pending != null &&
        {
          LearningCommand.generate,
          LearningCommand.replace,
        }.contains(pending.command) &&
        pending.assessmentId == null) {
      throw const FormatException('Missing saved evidence');
    }
    return LearningCheckpoint(
      jobId: data['job_id'] == null ? null : id(data['job_id']),
      assessmentId: data['assessment_id'] == null
          ? null
          : id(data['assessment_id']),
      planId: data['plan_id'] == null ? null : id(data['plan_id']),
      pending: pending,
      attempts: attempts,
      revision: revision,
    );
  }

  Future<bool> compareAndSet(
    String goal,
    LearningCheckpoint expected,
    LearningCheckpoint value,
  ) => _serialized(goal, () async {
    final current = await _read(goal);
    if (!expected.sameAs(current)) return false;
    await _write(goal, value.atRevision(current.revision + 1));
    return true;
  });

  Future<void> _write(String goal, LearningCheckpoint value) async {
    final op = value.pending;
    final saved = await preferences.setString(
      _key(goal),
      jsonEncode({
        'version': 1,
        'revision': value.revision,
        'attempts': value.attempts,
        'job_id': value.jobId,
        'assessment_id': value.assessmentId,
        'plan_id': value.planId,
        'pending': op == null
            ? null
            : {
                'command': op.command.name,
                'target': op.target,
                'key': op.key,
                'assessment_id': op.assessmentId,
              },
      }),
    );
    if (!saved) throw StateError('Checkpoint write failed');
  }
}
