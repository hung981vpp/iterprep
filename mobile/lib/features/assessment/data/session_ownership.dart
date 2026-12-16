import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/api_client.dart';
import '../../../core/storage/scoped_journal.dart';
import '../domain/assessment_session.dart';
import '../domain/reassessment.dart';
import 'reassessment_journal.dart';

Future<AssessmentHistoryEntry> sessionIdentity(
  ApiClient api,
  AssessmentSession session,
) async {
  String? cursor;
  final seen = <String>{};
  for (var page = 0; page < 50; page++) {
    final rows = await api.request(
      'goals/${session.goalId}/assessments',
      query: {'limit': 20, 'cursor': ?cursor},
    ) as List;
    for (final row in rows) {
      final id = row['id'] as String;
      if (!seen.add(id)) {
        throw const FormatException('Repeated history identity');
      }
      if (id == session.id) {
        final mode = row['mode'] as String,
            base = row['baseline_id'] as String?;
        if (!{'INITIAL', 'REASSESS'}.contains(mode) ||
            (mode == 'REASSESS') != (base != null)) {
          throw const FormatException('Session identity');
        }
        return AssessmentHistoryEntry(
          id,
          mode,
          base,
          row['status'] as String,
          DateTime.parse(row['created_at'] as String),
          null,
        );
      }
    }
    if (rows.length < 20) break;
    cursor = rows.last['id'] as String;
  }
  throw const ApiFailure(
    'Unverified session',
    code: 'assessment_identity_unavailable',
    statusCode: 409,
  );
}

/// Ownership never changes after binding; both routes use the same durable journal.
class SessionOwnership {
  SessionOwnership(this.preferences, this.user);
  final SharedPreferences preferences;
  final String user;
  String key(String id) => 'iterprep.assessment-owner.v1.$user.$id';
  Future<String?> owner(String id) =>
      ScopedJournal(key(id)).serialized(() async {
        await preferences.reload();
        return preferences.getString(key(id));
      });
  Future<void> claim(String id, String owner) =>
      ScopedJournal(key(id)).serialized(() async {
        await preferences.reload();
        final old = preferences.getString(key(id));
        if (old != null && old != owner) {
          throw const ApiFailure(
            'Different session owner',
            code: 'session_owned_elsewhere',
            statusCode: 409,
          );
        }
        if (old == null && !await preferences.setString(key(id), owner)) {
          throw StateError('Ownership save failed');
        }
      });
  Future<ReassessmentScope?> resolve(
    ApiClient api,
    AssessmentSession s,
    AssessmentHistoryEntry identity,
  ) async {
    final saved = await owner(s.id);
    if (saved == 'RECOVERY') return null;
    if (saved != null) return _decode(saved, s, identity);
    await preferences.reload();
    final matches = <String, ReassessmentScope>{};
    final prefix = 'iterprep.reassessment.v1.$user.';
    for (final k in preferences.getKeys().where((k) => k.startsWith(prefix))) {
      final parts = k.substring(prefix.length).split('.');
      if (parts.length != 4) throw const FormatException('Journal scope');
      final scope = ReassessmentScope(parts[0], parts[1], parts[2], parts[3]);
      if (scope.goalId != s.goalId || scope.baselineId != identity.baselineId) {
        continue;
      }
      final cp = await ReassessmentJournal(preferences, user).read(scope);
      if (cp.sessionId == s.id ||
          cp.pending?.target == s.id ||
          cp.pending?.assessmentId == s.id ||
          cp.pending?.action == ReassessmentAction.start) {
        matches[scope.key] = scope;
      }
    }
    if (matches.length > 1) throw const FormatException('Ambiguous journals');
    ReassessmentScope? scope = matches.values.firstOrNull;
    if (scope == null) {
      final raw = await api.request('goals/${s.goalId}/active-plan') as Map?;
      if (raw != null &&
          raw['goal_id'] == s.goalId &&
          raw['assessment_id'] == identity.baselineId) {
        final tasks = (raw['tasks'] as List)
            .where((t) => t['task_type'] == 'REASSESS')
            .toList();
        if (tasks.length == 1) {
          scope = ReassessmentScope(
            s.goalId,
            raw['id'] as String,
            tasks.single['id'] as String,
            identity.baselineId!,
          );
        }
      }
    }
    await claim(s.id, scope?.key ?? 'RECOVERY');
    return scope;
  }

  ReassessmentScope _decode(
    String value,
    AssessmentSession s,
    AssessmentHistoryEntry identity,
  ) {
    final p = value.split('.');
    if (p.length != 4 || p[0] != s.goalId || p[3] != identity.baselineId) {
      throw const FormatException('Owner scope mismatch');
    }
    return ReassessmentScope(p[0], p[1], p[2], p[3]);
  }

  Future<String?> pendingSession() async {
    await preferences.reload();
    final prefix = 'iterprep.assessment-owner.v1.$user.';
    final pending = <String>{};
    for (final key in preferences.getKeys().where(
      (k) => k.startsWith(prefix) && !k.endsWith('.cancel'),
    )) {
      final id = key.substring(prefix.length),
          value = preferences.getString(key)!;
      if (value == 'RECOVERY') {
        final raw = preferences.getString(_recovery(id));
        if (raw != null &&
            (jsonDecode(raw) as Map)['ack'] != true &&
            (jsonDecode(raw) as Map)['resolved'] != true) {
          pending.add(id);
        }
      } else {
        final p = value.split('.');
        if (p.length != 4) throw const FormatException('Owner record');
        final cp = await ReassessmentJournal(
          preferences,
          user,
        ).read(ReassessmentScope(p[0], p[1], p[2], p[3]));
        if (cp.pending != null &&
            (cp.sessionId == id ||
                cp.pending?.target == id ||
                cp.pending?.assessmentId == id)) {
          pending.add(id);
        }
      }
    }
    if (pending.length > 1) {
      throw const FormatException('Multiple pending owners');
    }
    return pending.firstOrNull;
  }

  String _recovery(String id) => '${key(id)}.cancel';
  Future<({String? pending, int attempts})> recovery(String id) =>
      ScopedJournal(_recovery(id)).serialized(() async {
        await preferences.reload();
        final raw = preferences.getString(_recovery(id));
        if (raw == null) return (pending: null, attempts: 0);
        final r = jsonDecode(raw) as Map;
        final attempts = r['attempts'] as int;
        if (attempts < 0 || attempts > 3) {
          throw const FormatException('Recovery bound');
        }
        return (
          pending: r['ack'] == true || r['resolved'] == true
              ? null
              : r['key'] as String?,
          attempts: attempts,
        );
      });
  Future<void> cancelUnbound(
    ApiClient api,
    AssessmentSession session,
    String key,
  ) => ScopedJournal(_recovery(session.id)).singleFlight<void>(key, () async {
    final identity = await sessionIdentity(api, session);
    if (identity.mode != 'REASSESS') {
      throw const FormatException('Recovery requires REASSESS');
    }
    await claim(session.id, 'RECOVERY');
    final storageKey = _recovery(session.id);
    final admitted = await ScopedJournal(storageKey).serialized(() async {
      await preferences.reload();
      final raw = preferences.getString(storageKey);
      final old = raw == null ? null : jsonDecode(raw) as Map;
      if (old != null && old['key'] != key) {
        throw StateError('Uncertain recovery belongs to another key');
      }
      if (old?['ack'] == true || old?['resolved'] == true) return false;
      final attempts = old?['attempts'] as int? ?? 0;
      if (attempts >= 3) return false;
      if (!await preferences.setString(
        storageKey,
        jsonEncode({'key': key, 'attempts': attempts + 1}),
      )) {
        throw StateError('Recovery save failed');
      }
      return true;
    });
    if (!admitted) return;
    // Terminal receipt remains replayable after a lost cancellation acknowledgement.
    dynamic receipt;
    String? reconciledStatus;
    try {
      receipt = await api.request(
        'assessments/${session.id}/cancel',
        method: 'POST',
        idempotencyKey: key,
      );
    } on ApiFailure catch (failure) {
      if (!failure.isDefinitiveRejection ||
          failure.code != 'assessment_terminal') {
        rethrow;
      }
      final exact = await api.request('assessments/${session.id}');
      if (exact is! Map ||
          exact['id'] != session.id ||
          exact['goal_id'] != session.goalId) {
        throw const FormatException('Terminal recovery session identity');
      }
      if (!{'COMPLETED', 'CANCELLED'}.contains(exact['status'])) rethrow;
      final verified = await sessionIdentity(api, session);
      if (verified.mode != 'REASSESS' ||
          verified.baselineId != identity.baselineId) {
        throw const FormatException('Terminal recovery baseline identity');
      }
      reconciledStatus = exact['status'] as String;
    }
    if (reconciledStatus == null &&
        (receipt is! Map ||
            receipt['id'] != session.id ||
            receipt['goal_id'] != session.goalId ||
            receipt['status'] != 'CANCELLED')) {
      throw const FormatException('Cancellation receipt');
    }
    await ScopedJournal(storageKey).serialized(() async {
      await preferences.reload();
      final raw = preferences.getString(storageKey);
      if (raw == null) return;
      final saved = jsonDecode(raw) as Map;
      if (saved['key'] == key) {
        if (reconciledStatus == null) {
          saved['ack'] = true;
          saved['outcome'] = 'CANCELLED';
        } else {
          saved['resolved'] = true;
          saved['outcome'] = 'TERMINAL_RECONCILED';
          saved['terminal_status'] = reconciledStatus;
        }
        if (!await preferences.setString(storageKey, jsonEncode(saved))) {
          throw StateError('Recovery acknowledgement save failed');
        }
      }
    });
    // Keep the key permanently: no new cancel operation can reset the bound.
  });
}
