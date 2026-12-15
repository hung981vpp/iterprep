import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/learning_plan.dart';

/// Identity/replay metadata only. Server reads remain authoritative.
class LearningJournal {
  LearningJournal(this.preferences, this.userId);
  final SharedPreferences preferences;
  final String userId;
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

  Future<LearningCheckpoint> read(String goal) async {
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
    );
  }

  Future<void> write(String goal, LearningCheckpoint value) async {
    final op = value.pending;
    final saved = await preferences.setString(
      _key(goal),
      jsonEncode({
        'version': 1,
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
