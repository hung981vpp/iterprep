import '../../../core/network/admin_api.dart';
import '../domain/ai_models.dart';

class ApiAiSettingsRepository implements AiSettingsRepository {
  ApiAiSettingsRepository(this.api);
  final AdminApi api;
  @override
  Future<AiConnectionCheck> checkConnection(String providerId) async =>
      AiConnectionCheck(
        await api.request(
          '$base/provider-versions/${_id(providerId)}/check-connection',
          method: 'POST',
          data: const <String, dynamic>{},
        ) as Map,
      );
  @override
  Future<AiConnectionSetup> startSetup(String providerId, String key) async =>
      AiConnectionSetup(
        await api.request(
          '$base/provider-versions/${_id(providerId)}/check-and-enable',
          method: 'POST',
          data: const <String, dynamic>{},
          key: key,
        ) as Map,
      );

  @override
  Future<AiConnectionSetup> setupStatus(String id) async => AiConnectionSetup(
    await api.request('$base/connection-setups/${_id(id)}') as Map,
  );
  @override
  Future<List<String>> discoverModels(String baseUrl, String apiKey) async {
    final body = <String, dynamic>{'base_url': baseUrl, 'bearer': apiKey};
    try {
      final data = await api.request(
        '$base/models/discover',
        method: 'POST',
        data: body,
      ) as Map;
      final models = data['models'];
      if (models is! List ||
          models.length > 2000 ||
          models.any((m) => m is! String || m.isEmpty || m.length > 200)) {
        throw const ApiFailure(
          'Danh sách model chưa hợp lệ. Bạn có thể nhập tên model.',
        );
      }
      return List<String>.unmodifiable(models.cast<String>());
    } finally {
      body.clear();
    }
  }

  static const base = 'admin/ai';
  static const resources = {
    'providers': 'provider-versions',
    'configs': 'operation-configs',
    'jobs': 'jobs',
    'indexes': 'indexes',
    'builds': 'reindexes',
  };
  String _resource(String value) =>
      resources[value] ?? (throw ArgumentError('Unsupported resource'));
  String _id(String value) {
    if (!RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    ).hasMatch(value)) {
      throw const ApiFailure('ID phải là UUID hợp lệ.');
    }
    return value;
  }

  @override
  Future<AiObservation> observe(String resource, {String? id}) async {
    final path = switch (resource) {
      'current' => 'operation-configs/current',
      'policies' => 'policies/current',
      'readiness' => 'readiness',
      'provider-readiness' => 'provider-versions/${_id(id!)}/test-readiness',
      'config-readiness' => 'operation-configs/${_id(id!)}/ai-readiness',
      _ => throw ArgumentError('Unsupported read'),
    };
    return AiObservation(await api.request('$base/$path') as Map);
  }

  @override
  Future<AiPage> page(
    String resource, {
    String? cursor,
    String? purpose,
    String? status,
  }) async {
    final path = resource == 'providers' ? 'providers' : _resource(resource);
    final data = await api.request(
      '$base/$path',
      query: {
        'limit': 25,
        (resource == 'indexes' ? 'after' : 'cursor'): ?cursor,
        'purpose': ?purpose,
        (resource == 'providers' ? 'state' : 'status'): ?status,
      },
    ) as Map;
    final items = (data['items'] as List)
        .map((e) => AiRecord(e as Map))
        .toList();
    return AiPage(
      items,
      resource == 'indexes'
          ? (items.length == 25 ? items.last.id : null)
          : data['next_cursor'] as String?,
    );
  }

  @override
  Future<AiRecord> detail(String resource, String id) async {
    final data =
        await api.request('$base/${_resource(resource)}/${_id(id)}') as Map;
    return AiRecord(switch (resource) {
      'providers' => data['provider'] as Map,
      'configs' => data['configuration'] as Map,
      'jobs' => data['job'] as Map,
      _ => data,
    });
  }

  @override
  Future<List<AiRecord>> sources(String id) async {
    final data = await api.request('$base/indexes/${_id(id)}/sources') as Map;
    return (data['items'] as List).map((e) => AiRecord(e as Map)).toList();
  }

  @override
  Future<AiImpact> impact(
    String resource,
    String id,
    String action,
  ) async => AiImpact(
    await api.request(
      '$base/${resource == 'credentials' ? 'credentials' : _resource(resource)}/${_id(id)}/impact',
      query: {'action': action},
    ) as Map,
  );
  @override
  Future<Map<String, dynamic>> preview(Map<String, dynamic> body) async {
    final value = await api.request(
      '$base/reindexes/preview',
      method: 'POST',
      data: body,
    ) as Map;
    return {
      for (final key in [
        'corpus_sha256',
        'expected_count',
        'embed_count',
        'copy_count',
        'planned_calls',
        'batch_size',
        'space',
      ])
        key: value[key],
    };
  }

  @override
  Future<AiRecord> command(
    String command,
    Map<String, dynamic> body, {
    required String key,
    String? id,
    AiImpact? impact,
  }) async {
    final path = switch (command) {
      'create-provider' => 'provider-versions',
      'create-config' => 'operation-configs',
      'test' => 'provider-versions/${_id(id!)}/tests',
      'verify' => 'provider-versions/${_id(id!)}/verify',
      'activate' => 'operation-configs/${_id(id!)}/activate',
      'cancel-test' => 'jobs/${_id(id!)}/cancel',
      'retire' => 'provider-versions/${_id(id!)}/retire',
      'revoke' => 'credentials/${_id(id!)}/revoke',
      'rollback' => 'operation-configs/${_id(id!)}/rollback',
      'build' => 'reindexes',
      'validate-index' => 'indexes/${_id(id!)}/validate',
      'bind-index' => 'index-operation-drafts',
      _ => throw const ApiFailure(
        'Thao tác này chưa được hỗ trợ. Cần hoàn tất kiểm tra vận hành trước khi cho phép kích hoạt AI.',
      ),
    };
    if (['retire', 'revoke', 'rollback', 'activate'].contains(command)) {
      if (impact == null ||
          impact.target != id ||
          impact.action.toLowerCase() != command ||
          impact.expired) {
        throw const ApiFailure('Tác động đã hết hạn. Vui lòng xem trước lại.');
      }
    }
    return AiRecord(
      await api.request(
        '$base/$path',
        method: 'POST',
        data: body,
        key: key,
        ifMatch: impact?.etag,
      ) as Map,
    );
  }
}
