import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/scoped_journal.dart';
import '../../learning/data/learning_journal.dart';
import '../domain/practice.dart';

class PracticeJournal {
  PracticeJournal(this.preferences, this.userId);
  final SharedPreferences preferences;
  final String userId;
  String _key(PracticeScope scope) =>
      'iterprep.practice.v1.$userId.${scope.key}';
  ScopedJournal _scope(PracticeScope scope) => ScopedJournal(_key(scope));
  Future<PracticeReceipt?> singleFlight(
    PracticeScope scope,
    PracticeMutation op,
    Future<PracticeReceipt?> Function() action,
  ) => _scope(scope).singleFlight<PracticeReceipt?>(
    jsonEncode([op.command.name, op.target, op.key, op.argument]),
    action,
  );
  Future<PracticeCheckpoint> read(PracticeScope scope) =>
      _scope(scope).serialized(() => _read(scope));
  Future<PracticeCheckpoint> _read(PracticeScope scope) async {
    await preferences.reload();
    final saved = preferences.getString(_key(scope));
    if (saved == null) return const PracticeCheckpoint();
    final raw = jsonDecode(saved) as Map;
    if (raw['version'] != 1) {
      throw const FormatException('Unsupported practice journal');
    }
    String? identity(String field) =>
        raw[field] == null ? null : LearningJournal.id(raw[field]);
    final data = raw['pending'] as Map?;
    final op = data == null
        ? null
        : PracticeMutation(
            PracticeCommand.values.byName(data['command'] as String),
            LearningJournal.id(data['target']),
            LearningJournal.id(data['key']),
            argument: data['argument'] as String?,
          );
    if (op != null) validate(scope, op);
    final attempts = raw['attempts'] as int, revision = raw['revision'] as int;
    if (attempts < 0 || attempts > 3 || revision < 0) {
      throw const FormatException('Invalid journal counter');
    }
    return PracticeCheckpoint(
      itemId: identity('item_id'),
      jobId: identity('job_id'),
      reportId: identity('report_id'),
      reportItemId: identity('report_item_id'),
      pending: op,
      attempts: attempts,
      revision: revision,
    );
  }

  static void validate(PracticeScope scope, PracticeMutation op) {
    for (final value in [
      scope.goalId,
      scope.planId,
      scope.taskId,
      op.target,
      op.key,
    ]) {
      LearningJournal.id(value);
    }
    if ({
          PracticeCommand.generate,
          PracticeCommand.issue,
          PracticeCommand.complete,
        }.contains(op.command) &&
        op.target != scope.taskId) {
      throw const FormatException('Task identity mismatch');
    }
    switch (op.command) {
      case PracticeCommand.generate:
        if (!{
          'INTRODUCTORY',
          'STANDARD',
          'CHALLENGING',
        }.contains(op.argument)) {
          throw const FormatException('Invalid difficulty');
        }
      case PracticeCommand.answer:
        if (op.argument == null ||
            !RegExp(r'^[A-Za-z0-9_-]{1,32}$').hasMatch(op.argument!)) {
          throw const FormatException('Invalid option identity');
        }
      case PracticeCommand.report:
        if (!practiceReports.contains(op.argument)) {
          throw const FormatException('Invalid report category');
        }
      default:
        if (op.argument != null) {
          throw const FormatException('Unexpected argument');
        }
    }
  }

  Future<bool> compareAndSet(
    PracticeScope scope,
    PracticeCheckpoint expected,
    PracticeCheckpoint value,
  ) => _scope(scope).serialized(() async {
    final current = await _read(scope);
    if (!expected.sameAs(current)) return false;
    final next = value.atRevision(current.revision + 1), op = value.pending;
    if (op != null) validate(scope, op);
    final saved = await preferences.setString(
      _key(scope),
      jsonEncode({
        'version': 1,
        'revision': next.revision,
        'attempts': next.attempts,
        'item_id': next.itemId,
        'job_id': next.jobId,
        'report_id': next.reportId,
        'report_item_id': next.reportItemId,
        'pending': op == null
            ? null
            : {
                'command': op.command.name,
                'target': op.target,
                'key': op.key,
                'argument': op.argument,
              },
      }),
    );
    if (!saved) throw StateError('Practice checkpoint save failed');
    return true;
  });
}
