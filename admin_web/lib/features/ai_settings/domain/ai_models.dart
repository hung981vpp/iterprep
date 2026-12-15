import 'dart:convert';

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
  bool sameEpoch(AiObservation other) =>
      jsonEncode(epochs) == jsonEncode(other.epochs);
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
