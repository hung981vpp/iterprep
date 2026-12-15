import 'dart:convert';

import '../../../core/network/api_client.dart';
import '../../assessment/data/api_assessment_repository.dart';
import '../../career/domain/career_goal.dart';
import '../domain/competency_profile.dart';
import '../domain/competency_repository.dart';

class ApiCompetencyRepository implements CompetencyRepository {
  ApiCompetencyRepository(this.api);
  final ApiClient api;
  static const stale = CompetencyProfile(
    availability: CompetencyAvailability.stale,
  );
  static const insufficient = CompetencyProfile(
    availability: CompetencyAvailability.insufficient,
  );

  @override
  Future<CompetencyProfile> load(CareerGoal goal) async {
    if (goal.id == null ||
        goal.frameworkId == null ||
        goal.version == null ||
        !goal.isCurrent) {
      return stale;
    }
    try {
      final summary = Map<String, dynamic>.from(
        await api.request('goals/${goal.id}/skill-summary') as Map,
      );
      if (summary['available'] as bool != true) {
        // Do not copy any unpublished numeric fields, including malformed extra rows.
        final history = await api.request(
          'goals/${goal.id}/assessments',
          query: {'limit': 1},
        ) as List;
        return history.isEmpty
            ? const CompetencyProfile(
                availability: CompetencyAvailability.empty,
              )
            : insufficient;
      }
      final id = summary['assessment_id'] as String;
      final framework =
          await api.request('catalog/frameworks/${goal.frameworkId}') as Map;
      if (framework['id'] != goal.frameworkId ||
          framework['version'] != goal.version) {
        return stale;
      }
      final session = ApiAssessmentRepository.parse(
        await api.request('assessments/$id/result'),
      );
      if (session.id != id || session.goalId != goal.id) return stale;
      if (session.status != 'COMPLETED' ||
          !session.resultAvailable ||
          session.measurementMode != 'CALIBRATED') {
        return insufficient;
      }
      final rows = _rows(summary);
      final definitions = <String, Map>{};
      for (final raw in framework['skills'] as List) {
        final s = raw as Map;
        final key = s['id'] as String;
        if (definitions.containsKey(key)) {
          throw const FormatException('Duplicate framework skill');
        }
        definitions[key] = s;
      }
      final measured = {for (final s in session.results) s.skillId: s};
      if (measured.length != session.results.length ||
          rows.isEmpty ||
          rows.length != definitions.length ||
          rows.length != measured.length ||
          !rows.keys.every(
            (key) => definitions.containsKey(key) && measured.containsKey(key),
          )) {
        return stale;
      }
      final scales = rows.values.map((r) => r['scale_key'] as String).toSet();
      if (scales.length != 1 || scales.single.isEmpty) return stale;
      final skills = <CompetencySkill>[];
      for (final entry in definitions.entries) {
        final row = rows[entry.key]!,
            definition = entry.value,
            s = measured[entry.key]!;
        final target = _finite(row['target_theta']);
        if (target != _finite(definition['target_theta']) ||
            row['status'] != s.status ||
            row['evidence_count'] != s.evidenceCount ||
            row['theta_hat'] != s.theta ||
            row['posterior_sd'] != s.sd) {
          return stale;
        }
        final status = row['status'] as String,
            count = row['evidence_count'] as int;
        if (!{'MET', 'BELOW', 'INSUFFICIENT'}.contains(status) || count < 0) {
          throw const FormatException('Skill result');
        }
        final name = definition['name'] as String;
        if (name.trim().isEmpty) throw const FormatException('Skill name');
        final theta = status == 'INSUFFICIENT'
            ? null
            : _finite(row['theta_hat']);
        final sd = status == 'INSUFFICIENT' || row['posterior_sd'] == null
            ? null
            : _finite(row['posterior_sd']);
        if (sd != null && sd < 0) throw const FormatException('Uncertainty');
        skills.add(
          CompetencySkill(
            id: entry.key,
            name: name,
            status: status,
            evidenceCount: count,
            target: target,
            theta: theta,
            sd: sd,
          ),
        );
      }
      // Independent GETs are observations; never combine a known changed summary.
      final latest = await api.request('goals/${goal.id}/skill-summary') as Map;
      if (latest['available'] != true ||
          latest['assessment_id'] != id ||
          _signature(_rows(latest)) != _signature(rows)) {
        return stale;
      }
      return CompetencyProfile(
        availability: CompetencyAvailability.published,
        assessmentId: id,
        skills: List.unmodifiable(skills),
      );
    } on ApiFailure catch (e) {
      if (e.code == 'goal_not_current' ||
          e.code == 'goal_not_found' ||
          e.statusCode == 404) {
        return stale;
      }
      rethrow;
    }
  }

  static double _finite(dynamic raw) {
    final number = (raw as num).toDouble();
    if (!number.isFinite) throw const FormatException('Finite result required');
    return number;
  }

  static Map<String, Map> _rows(Map raw) {
    final result = <String, Map>{};
    for (final value in raw['skills'] as List) {
      final row = value as Map, key = row['skill_id'] as String;
      if (result.containsKey(key)) {
        throw const FormatException('Duplicate result');
      }
      result[key] = row;
    }
    return result;
  }

  static String _signature(Map<String, Map> rows) {
    final keys = rows.keys.toList()..sort();
    return jsonEncode([
      for (final key in keys)
        [
          key,
          rows[key]!['status'],
          rows[key]!['evidence_count'],
          rows[key]!['theta_hat'],
          rows[key]!['posterior_sd'],
          rows[key]!['target_theta'],
          rows[key]!['scale_key'],
        ],
    ]);
  }
}
