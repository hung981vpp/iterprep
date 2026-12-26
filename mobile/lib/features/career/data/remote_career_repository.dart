import 'dart:math';

import '../../../core/network/api_client.dart';
import '../domain/career_catalog.dart';
import '../domain/career_framework.dart';
import '../domain/career_goal.dart';
import '../domain/career_repository.dart';
import '../domain/career_role.dart';

/// Memory is scoped to one API client/user. Legacy goal.v1 is never overwritten.
class RemoteCareerRepository implements CareerRepository {
  RemoteCareerRepository(this.api);
  final ApiClient api;
  CareerGoal? _current;
  int _refreshVersion = 0;
  String? _pendingFramework, _pendingKey;
  @override
  CareerGoal? loadGoal() => _current;

  CareerFramework _framework(Map<String, dynamic> json) => CareerFramework(
    id: json['id'] as String,
    careerRoleId: json['career_role_id'] as String?,
    role: json['role'] as String,
    level: switch (json['level']) {
      'INTERN' => 'Intern',
      'FRESHER' => 'Fresher',
      'JUNIOR' => 'Junior',
      _ => throw const FormatException('Unknown level'),
    },
    technology: json['technology_name'] as String,
    version: json['version'] as int,
    exploratory: json['measurement_mode'] == 'EXPLORATORY',
    skills: (json['skills'] as List)
        .map((s) => (s as Map)['name'] as String)
        .toList(),
  );

  Future<List<Map<String, dynamic>>> _pages(String path) async {
    final result = <Map<String, dynamic>>[];
    final seen = <String>{};
    String? cursor;
    do {
      final page = await api.request(
        path,
        query: {'limit': 100, 'cursor': ?cursor},
      ) as Map;
      result.addAll((page['items'] as List).cast<Map<String, dynamic>>());
      cursor = page['next_cursor'] as String?;
      if (cursor != null && !seen.add(cursor)) {
        throw const FormatException('Repeated cursor');
      }
    } while (cursor != null);
    return result;
  }

  @override
  Future<List<CareerRole>> fetchRoles() async {
    final rows = await api.request('catalog/roles') as List;
    return rows
        .map((row) {
          final json = row as Map<String, dynamic>;
          return CareerRole(
            id: json['id'] as String,
            code: json['code'] as String,
            name: json['name'] as String,
          );
        })
        .toList(growable: false);
  }

  @override
  Future<CareerCatalog> fetchCatalog() async => CareerCatalog.published(
    (await _pages('catalog/frameworks')).map(_framework).toList(),
  );
  @override
  Future<List<CareerGoal>> history() async =>
      (await _pages('goals')).map((row) {
        final f = _framework(row['framework'] as Map<String, dynamic>);
        return CareerGoal(
          id: row['id'] as String,
          frameworkId: f.id,
          role: f.role,
          level: f.level,
          technology: f.technology,
          version: f.version,
          isCurrent: row['is_current'] as bool,
        );
      }).toList();
  @override
  Future<CareerGoal?> refreshGoal() async {
    final version = ++_refreshVersion;
    final goals = await history();
    if (version == _refreshVersion) {
      _current = goals.where((g) => g.isCurrent).firstOrNull;
    }
    return _current;
  }

  @override
  Future<void> saveGoal(CareerGoal goal) async {
    final framework = goal.frameworkId;
    if (framework == null) {
      throw const ApiFailure('Hãy chọn mục tiêu đang được mở đăng ký.');
    }
    if (_pendingFramework != framework) {
      _pendingFramework = framework;
      _pendingKey = _uuid();
    }
    await api.request(
      'goals',
      method: 'POST',
      data: {'framework_id': framework},
      idempotencyKey: _pendingKey,
    );
    // A receipt can describe an earlier selection. Read current server state after acknowledgement.
    final confirmed = await refreshGoal();
    if (confirmed == null) {
      throw const ApiFailure(
        'Chưa xác nhận được mục tiêu đã lưu. Bạn thử lại nhé.',
        code: 'goal_confirmation_pending',
      );
    }
    _pendingFramework = _pendingKey = null;
  }

  static String _uuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final s = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }
}
