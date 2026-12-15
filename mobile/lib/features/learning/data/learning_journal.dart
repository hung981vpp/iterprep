import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/scoped_journal.dart';
import '../domain/learning_plan.dart';

/// Identity/replay metadata only. Server reads remain authoritative.
class LearningJournal {
  LearningJournal(this.preferences, this.userId);
  final SharedPreferences preferences;
  final String userId;
  ScopedJournal _scope(String goal) => ScopedJournal(_key(goal));
  Future<void> singleFlight(
    String goal,
    LearningMutation op,
    Future<void> Function() action,
  ) => _scope(goal).singleFlight<void>(
    jsonEncode([op.command.name, op.target, op.key, op.assessmentId]),
    action,
  );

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
      _scope(goal).serialized(() => _read(goal));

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
          LearningCommand.adjust,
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
  ) => _scope(goal).serialized(() async {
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
