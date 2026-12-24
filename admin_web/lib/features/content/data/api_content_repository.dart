import 'dart:convert';
import 'dart:math';

import '../../../core/network/admin_api.dart';
import '../domain/content_models.dart';

class ApiContentRepository implements ContentRepository {
  ApiContentRepository(this.api);
  final AdminApi api;
  final Map<String, String> _keys = {};
  static const base = 'admin/content';
  String _path(CatalogKind kind) =>
      kind == CatalogKind.skill ? 'skills' : 'technologies';
  CatalogItem _item(Map json, CatalogKind kind) => CatalogItem(
    id: (json['id'] ?? json['code']) as String,
    code: json['code'] as String,
    name: json['name'] as String,
    active: json['is_active'] as bool,
    description: json['description'] as String?,
    misconceptions: (json['misconceptions'] as List? ?? []).cast<String>(),
  );
  ContentFramework _frame(Map json) => ContentFramework(
    id: json['id'] as String,
    roleId: json['career_role_id'] as String,
    role: json['role'] as String,
    level: json['level'] as String,
    technology: json['technology'] as String,
    technologyName: json['technology_name'] as String,
    version: json['version'] as int,
    revision: json['revision'] as int,
    status: json['status'] as String,
    approvedBy: json['approved_by'] as String?,
    approvalNote: json['approval_note'] as String?,
    publishedAt: json['published_at'] as String?,
    reviewContent: Map<String, dynamic>.from(
      json['review_content'] as Map? ?? {},
    ),
    skills: [
      for (final row in json['skills'] as List)
        SkillTarget(
          skillId: row['id'] as String,
          name: row['name'] as String,
          weight: (row['weight'] as num).toDouble(),
          theta: (row['target_theta'] as num?)?.toDouble(),
          required: row['is_required'] as bool,
        ),
    ],
  );
  List<Map<String, dynamic>> _targets(List<SkillTarget> skills) => [
    for (final s in skills)
      {
        'skill_id': s.skillId,
        'weight': s.weight,
        'target_theta': s.theta,
        'is_required': s.required,
      },
  ];
  Future<List<Map>> _pages(String path) async {
    final result = <Map>[];
    final seen = <String>{};
    String? cursor;
    do {
      final page = await api.request(
        '$base/$path',
        query: {'limit': 100, 'cursor': ?cursor},
      ) as Map;
      result.addAll((page['items'] as List).cast<Map>());
      cursor = page['next_cursor'] as String?;
      if (cursor != null && !seen.add(cursor)) {
        throw const ApiFailure(
          'Máy chủ trả phân trang chưa hợp lệ. Vui lòng tải lại.',
        );
      }
    } while (cursor != null);
    return result;
  }

  @override
  Future<List<CareerRole>> roles() async => [
    for (final r in await api.request('$base/roles') as List)
      CareerRole(
        r['id'] as String,
        r['name'] as String,
        r['is_active'] as bool,
      ),
  ];
  @override
  Future<List<CatalogItem>> catalog(CatalogKind kind) async =>
      (await _pages(_path(kind))).map((r) => _item(r, kind)).toList();
  @override
  Future<CatalogItem> saveCatalog(
    CatalogKind kind, {
    String? id,
    required String code,
    required String name,
    String? description,
    List<String> misconceptions = const [],
    bool active = true,
  }) async {
    final data = <String, dynamic>{
      if (id == null) 'code': code,
      'name': name,
      if (id != null) 'is_active': active,
      if (kind == CatalogKind.skill) ...{
        'description': description,
        'misconceptions': misconceptions,
      },
    };
    final result = await api.request(
      '$base/${_path(kind)}${id == null ? '' : '/$id'}',
      method: id == null ? 'POST' : 'PATCH',
      data: data,
    ) as Map;
    return _item(result, kind);
  }

  @override
  Future<List<ContentFramework>> frameworks() async =>
      (await _pages('frameworks')).map(_frame).toList();
  @override
  Future<ContentFramework> framework(String id) async =>
      _frame(await api.request('$base/frameworks/$id') as Map);
  Future<ContentFramework> _create(
    String path,
    Map<String, dynamic> data,
  ) async {
    final signature = '$path:${jsonEncode(data)}';
    final key = _keys.putIfAbsent(signature, _uuid);
    final receipt = await api.request(
      '$base/$path',
      method: 'POST',
      data: data,
      key: key,
    ) as Map;
    // Receipt may describe an older revision: load the current resource before editing.
    final latest = await framework(receipt['id'] as String);
    _keys.remove(signature);
    return latest;
  }

  @override
  Future<ContentFramework> createFramework(
    String roleId,
    String level,
    String technology,
    List<SkillTarget> skills,
  ) => _create('frameworks', {
    'career_role_id': roleId,
    'level': level,
    'technology': technology,
    'skills': _targets(skills),
  });
  @override
  Future<ContentFramework> updateSkills(
    ContentFramework frame,
    List<SkillTarget> skills,
  ) async => _frame(
    await api.request(
      '$base/frameworks/${frame.id}/skills',
      method: 'PUT',
      data: {'expected_revision': frame.revision, 'skills': _targets(skills)},
    ) as Map,
  );
  @override
  Future<ContentFramework> clone(ContentFramework frame) => _create(
    'frameworks/${frame.id}/clone',
    {'expected_revision': frame.revision},
  );
  @override
  Future<void> delete(ContentFramework frame) async {
    await api.request(
      '$base/frameworks/${frame.id}',
      method: 'DELETE',
      data: {'expected_revision': frame.revision},
    );
  }

  @override
  Future<PublicationReport> check(String id) async {
    final json =
        await api.request('$base/frameworks/$id/publication-check') as Map;
    return PublicationReport(json['revision'] as int, json['ready'] as bool, [
      for (final issue in json['issues'] as List)
        switch (issue['code']) {
          'missing_target' => 'Chưa xác định mức mục tiêu có căn cứ cho một kỹ năng. Có thể lưu nháp và bổ sung sau.',
          'empty_framework' =>
            'Cần ít nhất một kỹ năng có trọng số và mức mục tiêu.',
          'inactive_role' => 'Vị trí nghề nghiệp đã ngừng hoạt động.',
          'inactive_technology' => 'Công nghệ đã ngừng hoạt động.',
          'inactive_skill' => 'Một kỹ năng trong khung đã ngừng hoạt động.',
          'published_version_exists' =>
            'Đã có phiên bản công bố. Cần ngừng sử dụng bản đó trước.',
          'not_draft' => 'Chỉ kiểm tra công bố cho bản nháp.',
          _ => 'Có điều kiện chưa đáp ứng. Vui lòng tải lại khung.',
        },
    ]);
  }

  @override
  Future<ContentFramework> publish(ContentFramework frame, String note) async =>
      _frame(
        await api.request(
          '$base/frameworks/${frame.id}/publish',
          method: 'POST',
          data: {'expected_revision': frame.revision, 'approval_note': note},
        ) as Map,
      );
  @override
  Future<ContentFramework> retire(ContentFramework frame) async => _frame(
    await api.request(
      '$base/frameworks/${frame.id}/retire',
      method: 'POST',
      data: {'expected_revision': frame.revision},
    ) as Map,
  );
  String _uuid() {
    final r = Random.secure();
    final b = List.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 15) | 64;
    b[8] = (b[8] & 63) | 128;
    final s = b.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }
}
