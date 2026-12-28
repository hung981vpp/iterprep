import 'dart:convert';

import 'ai_forms.dart';

/// Only display-safe fields from the backend allowlist. No raw envelope is retained.
class AiRecord {
  AiRecord(Map<dynamic, dynamic> source)
    : fields = Map.unmodifiable({
        for (final k in allowed)
          if (source.containsKey(k)) k: source[k],
      });
  static const allowed = {
    'id',
    'provider_key',
    'version',
    'state',
    'status',
    'purpose',
    'created_at',
    'config_fingerprint',
    'fingerprint',
    'base_url',
    'model',
    'adapter',
    'profile',
    'credential_id',
    'credential_configured',
    'credential_state',
    'capabilities',
    'data_scope',
    'verification_ref',
    'usable_for_v2',
    'enabled_for_app',
    'activation_blockers',
    'ai_contract',
    'source_config_id',
    'provider_refs',
    'execution_budget',
    'blockers',
    'deadline_at',
    'evidence_class',
    'result_code',
    'reserved_units',
    'unit_definition_id',
    'index_key',
    'environment',
    'embedding_space_id',
    'space_sha256',
    'dimensions',
    'corpus_sha256',
    'sha256',
    'expected_count',
    'stored_count',
    'validation',
    'usable',
    'content_sha256',
    'provider_id',
    'check_id',
    'index_id',
    'provider_calls',
    'usage_known',
    'source_version_id',
    'source_checksum',
    'chunk_manifest_sha256',
  };
  final Map<String, dynamic> fields;
  String text(String key) => fields[key]?.toString() ?? '';
  String get id => text('id');
  String get status => text('state').isEmpty ? text('status') : text('state');
  int number(String key) => (fields[key] as num?)?.toInt() ?? 0;
  bool flag(String key) => fields[key] == true;
  List<String> strings(String key) =>
      (fields[key] as List? ?? []).map((e) => '$e').toList();
}

class AiPage {
  const AiPage(this.items, this.cursor);
  final List<AiRecord> items;
  final String? cursor;
}

class AiObservation {
  AiObservation(Map source)
    : readAt = source['read_at']?.toString(),
      epochs = Map.unmodifiable(
        Map<String, dynamic>.from(source['snapshot_ref'] as Map? ?? {}),
      ),
      current = source['current'] is Map ? AiRecord(source['current']) : null,
      state = source['state']?.toString(),
      blockers = List.unmodifiable(
        (source['blockers'] as List? ?? []).map((e) => '$e'),
      ),
      gates = List.unmodifiable(
        (source['gates'] as List? ?? []).map(
          (e) => Map<String, dynamic>.from(e as Map),
        ),
      ),
      policies = Map.unmodifiable(
        Map<String, dynamic>.from(source['policies'] as Map? ?? {}),
      ),
      controlReady = source['control_plane_ready'] == true;
  final String? readAt, state;
  final Map<String, dynamic> epochs, policies;
  final AiRecord? current;
  final List<String> blockers;
  final List<Map<String, dynamic>> gates;
  final bool controlReady;
  AiProviderDefaults? get providerDefaults =>
      AiProviderDefaults.fromPolicy(policies['security_id']);
  bool sameEpoch(AiObservation other) =>
      jsonEncode(epochs) == jsonEncode(other.epochs);
}

/// Transport ceilings and the exact policy reference come only from the server.
class AiProviderDefaults {
  AiProviderDefaults._(Map<String, dynamic> policy, Map<String, dynamic> limits)
    : policyRef = Map.unmodifiable(policy),
      limits = Map.unmodifiable(limits);
  final Map<String, dynamic> policyRef, limits;

  static AiProviderDefaults? fromPolicy(dynamic policy) {
    if (policy is! Map ||
        policy['status'] != 'AVAILABLE' ||
        policy['signature'] != 'VALID' ||
        policy['ref'] is! Map ||
        policy['limits'] is! Map) {
      return null;
    }
    final ref = policy['ref'] as Map;
    if (ref['id'] is! String ||
        ref['sha256'] is! String ||
        ref['environment'] is! String ||
        ref['version'] is! int ||
        (ref['version'] as int) < 1 ||
        !RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(ref['id']) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(ref['sha256']) ||
        !RegExp(r'^[a-z][a-z0-9_-]{0,31}$').hasMatch(ref['environment'])) {
      return null;
    }
    try {
      return AiProviderDefaults._(
        {
          for (final key in ['id', 'version', 'sha256', 'environment'])
            key: ref[key],
        },
        validateAiFields(limitFields, {
          for (final f in limitFields)
            f.key: (policy['limits'][f.key] ?? '').toString(),
        }),
      );
    } on FormatException {
      return null;
    }
  }
}

class AiImpact {
  AiImpact(Map source)
    : target = source['target_id'] as String,
      action = source['action'] as String,
      token = source['confirmation_token'] as String,
      etag = source['etag'] as String,
      expiresAt = source['expires_at'] as int,
      counts = Map.unmodifiable(Map<String, int>.from(source['counts'] as Map));
  final String target, action, token, etag;
  final int expiresAt;
  final Map<String, int> counts;
  bool get expired =>
      DateTime.now().millisecondsSinceEpoch ~/ 1000 >= expiresAt;
}

abstract interface class AiSettingsRepository {
  Future<AiConnectionCheck> checkConnection(String providerId);
  Future<AiConnectionSetup> startSetup(String providerId, String key);
  Future<AiConnectionSetup> setupStatus(String id);
  Future<List<String>> discoverModels(String baseUrl, String apiKey);
  Future<AiObservation> observe(String resource, {String? id});
  Future<AiPage> page(
    String resource, {
    String? cursor,
    String? purpose,
    String? status,
  });
  Future<AiRecord> detail(String resource, String id);
  Future<List<AiRecord>> sources(String id);
  Future<AiImpact> impact(String resource, String id, String action);
  Future<AiRecord> command(
    String command,
    Map<String, dynamic> body, {
    required String key,
    String? id,
    AiImpact? impact,
  });
  Future<Map<String, dynamic>> preview(Map<String, dynamic> body);
}

class AiConnectionCheck {
  AiConnectionCheck(Map source)
    : providerId = source['provider_id'] as String,
      model = source['model'] as String,
      checkedAt = DateTime.parse(source['checked_at'] as String) {
    if (source['status'] != 'CONNECTED' ||
        model.isEmpty ||
        model.length > 200 ||
        source['model_count'] is! int ||
        source['model_count'] < 1 ||
        source['model_count'] > 2000) {
      throw const FormatException('Kết quả kiểm tra chưa hợp lệ.');
    }
  }
  final String providerId, model;
  final DateTime checkedAt;
}

class AiConnectionSetup {
  AiConnectionSetup(Map source)
    : id = source['id'] as String,
      providerId = source['provider_id'] as String,
      status = source['status'] as String,
      phase = source['phase'] as String,
      code = source['result_code'] as String?,
      configId = source['active_config_id'] as String? {
    final uuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    if (!uuid.hasMatch(id) ||
        !uuid.hasMatch(providerId) ||
        configId != null && !uuid.hasMatch(configId!) ||
        status != 'SUCCEEDED' && configId != null ||
        !{'QUEUED', 'RUNNING', 'SUCCEEDED', 'FAILED'}.contains(status) ||
        !{
          'PREPARING',
          'TESTING',
          'VERIFYING',
          'ACTIVATING',
          'DONE',
        }.contains(phase) ||
        status == 'SUCCEEDED' &&
            (configId == null || code != 'setup_enabled')) {
      throw const FormatException('Trạng thái kết nối chưa hợp lệ.');
    }
  }
  final String id, providerId, status, phase;
  final String? code, configId;
  bool get pending => status == 'QUEUED' || status == 'RUNNING';
  String get message => pending
      ? switch (phase) {
          'TESTING' => 'Đang kiểm tra API…',
          'VERIFYING' => 'Đang xác minh kết quả…',
          'ACTIVATING' => 'Đang bật dịch vụ…',
          _ => 'Đang chuẩn bị kiểm tra…',
        }
      : status == 'SUCCEEDED'
      ? 'Đã kiểm tra và bật trong ứng dụng.'
      : switch (code) {
          'setup_test_authorization_missing' =>
            'Máy chủ chưa được cấp hạn mức kiểm tra API.',
          'setup_api_check_failed' =>
            'API chưa vượt qua kiểm tra. Kiểm tra lại địa chỉ, model và khóa.',
          'setup_acceptance_missing' =>
            'API đã phản hồi đúng. Còn thiếu xác nhận sử dụng trên máy chủ.',
          'setup_application_config_missing' =>
            'Máy chủ chưa có đủ cấu hình AI và dữ liệu tìm kiếm để bật.',
          'setup_application_config_ambiguous' => 'Có nhiều cấu hình phù hợp. Người vận hành cần chọn cấu hình dùng cho ứng dụng.',
          'setup_configuration_changed' =>
            'Cấu hình vừa thay đổi. Hãy tải lại rồi thử lại.',
          'setup_operational_provider_required' =>
            'Kết nối thử nghiệm không được bật cho ứng dụng.',
          'setup_expired' =>
            'Chưa hoàn tất trong thời gian cho phép. Kết nối vẫn được lưu.',
          _ => 'Chưa bật được dịch vụ. Kết nối vẫn được lưu; hãy kiểm tra trạng thái trước khi thử lại.',
        };
}
