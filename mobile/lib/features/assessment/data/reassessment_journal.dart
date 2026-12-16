import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/scoped_journal.dart';
import '../../learning/data/learning_journal.dart';
import '../domain/reassessment.dart';

class ReassessmentJournal {
  ReassessmentJournal(this.preferences, this.userId);
  final SharedPreferences preferences;
  final String userId;
  String _key(ReassessmentScope scope) =>
      'iterprep.reassessment.v1.$userId.${scope.key}';
  ScopedJournal _scope(ReassessmentScope scope) => ScopedJournal(_key(scope));
  Future<void> singleFlight(
    ReassessmentScope scope,
    ReassessmentMutation op,
    Future<void> Function() action,
  ) => _scope(scope).singleFlight<void>(
    jsonEncode([
      op.action.name,
      op.target,
      op.key,
      op.itemId,
      op.optionId,
      op.assessmentId,
    ]),
    action,
  );
  static void validate(ReassessmentScope s, ReassessmentMutation op) {
    for (final id in [
      s.goalId,
      s.planId,
      s.taskId,
      s.baselineId,
      op.target,
      op.key,
      if (op.itemId != null) op.itemId!,
      if (op.assessmentId != null) op.assessmentId!,
    ]) {
      LearningJournal.id(id);
    }
    if (op.action == ReassessmentAction.start && op.target != s.goalId ||
        op.action == ReassessmentAction.complete && op.target != s.taskId) {
      throw const FormatException('Operation scope');
    }
    if ((op.action == ReassessmentAction.complete) !=
        (op.assessmentId != null)) {
      throw const FormatException('Completion assessment pin');
    }
    if (op.action == ReassessmentAction.answer) {
      if (op.itemId == null ||
          op.optionId == null ||
          !RegExp(r'^[A-Za-z0-9_-]{1,32}$').hasMatch(op.optionId!)) {
        throw const FormatException('Answer identity');
      }
    } else if (op.itemId != null || op.optionId != null) {
      throw const FormatException('Unexpected answer');
    }
  }

  Future<ReassessmentCheckpoint> read(ReassessmentScope scope) =>
      _scope(scope).serialized(() => _read(scope));
  Future<ReassessmentCheckpoint> _read(ReassessmentScope scope) async {
    await preferences.reload();
    final saved = preferences.getString(_key(scope));
    if (saved == null) return const ReassessmentCheckpoint();
    final raw = jsonDecode(saved) as Map;
    if (raw['version'] != 1) throw const FormatException('Journal version');
    final p = raw['pending'] as Map?;
    final op = p == null
        ? null
        : ReassessmentMutation(
            ReassessmentAction.values.byName(p['action'] as String),
            LearningJournal.id(p['target']),
            LearningJournal.id(p['key']),
            itemId: p['item_id'] == null
                ? null
                : LearningJournal.id(p['item_id']),
            optionId: p['option_id'] as String?,
            assessmentId: p['assessment_id'] as String?,
          );
    if (op != null) validate(scope, op);
    final attempts = raw['attempts'] as int, revision = raw['revision'] as int;
    if (attempts < 0 || attempts > 3 || revision < 0) {
      throw const FormatException('Journal counter');
    }
    return ReassessmentCheckpoint(
      sessionId: raw['session_id'] == null
          ? null
          : LearningJournal.id(raw['session_id']),
      pending: op,
      attempts: attempts,
      revision: revision,
    );
  }

  Future<bool> compareAndSet(
    ReassessmentScope scope,
    ReassessmentCheckpoint expected,
    ReassessmentCheckpoint next,
  ) => _scope(scope).serialized(() async {
    final current = await _read(scope);
    if (!expected.sameAs(current)) return false;
    final op = next.pending;
    if (op != null) validate(scope, op);
    if (next.sessionId != null) LearningJournal.id(next.sessionId);
    if (next.attempts < 0 || next.attempts > 3) {
      throw const FormatException('Attempt bound');
    }
    final saved = await preferences.setString(
      _key(scope),
      jsonEncode({
        'version': 1,
        'revision': current.revision + 1,
        'session_id': next.sessionId,
        'attempts': next.attempts,
        'pending': op == null
            ? null
            : {
                'action': op.action.name,
                'target': op.target,
                'key': op.key,
                'item_id': op.itemId,
                'option_id': op.optionId,
                'assessment_id': op.assessmentId,
              },
      }),
    );
    if (!saved) throw StateError('Checkpoint write failed');
    return true;
  });
}
