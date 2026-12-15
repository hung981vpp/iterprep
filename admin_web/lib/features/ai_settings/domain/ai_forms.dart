import 'dart:math';

String aiUuid() {
  final bytes = List.generate(16, (_) => Random.secure().nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final h = bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

class AiField {
  const AiField(
    this.key,
    this.label, {
    this.type = 'text',
    this.optional = false,
    this.choices,
    this.hint,
  });
  final String key, label, type;
  final bool optional;
  final Map<String, String>? choices;
  final String? hint;
}

const limitFields = [
  AiField('connect_seconds', 'Giới hạn kết nối (giây)', type: 'double'),
  AiField('read_seconds', 'Giới hạn đọc (giây)', type: 'double'),
  AiField('write_seconds', 'Giới hạn gửi (giây)', type: 'double'),
  AiField('pool_seconds', 'Giới hạn chờ connection (giây)', type: 'double'),
  AiField('dns_seconds', 'Giới hạn DNS (giây)', type: 'double'),
  AiField('max_request_bytes', 'Request tối đa (bytes)', type: 'int'),
  AiField('max_response_bytes', 'Response tối đa (bytes)', type: 'int'),
  AiField('max_header_bytes', 'Header tối đa (bytes)', type: 'int'),
  AiField('max_json_depth', 'Độ sâu JSON tối đa', type: 'int'),
  AiField('max_json_items', 'Số phần tử JSON tối đa', type: 'int'),
  AiField('max_concurrency', 'Số request đồng thời tối đa', type: 'int'),
  AiField('max_dns_addresses', 'Số địa chỉ DNS tối đa', type: 'int'),
  AiField('max_embedding_batch', 'Batch embedding tối đa', type: 'int'),
];
List<AiField> aiFormFields(String mode, String purpose) => switch (mode) {
  'create-provider' => [
    const AiField(
      'data_scope',
      'Phạm vi dữ liệu',
      optional: true,
      choices: {
        'TEST': 'TEST — chỉ fixture cô lập',
        'OPERATIONAL': 'Vận hành — bắt buộc live evidence',
      },
    ),
    const AiField('base_url', 'Base URL HTTPS'),
    const AiField('model', 'Model chính xác'),
    AiField(
      'adapter',
      'Giao thức',
      choices: purpose == 'GENERATION'
          ? const {
              'OPENAI_RESPONSES_V1': 'Responses API',
              'OPENAI_CHAT_COMPLETIONS_V1': 'Chat Completions',
            }
          : const {'OPENAI_EMBEDDINGS_V1': 'Embeddings API'},
    ),
    AiField(
      'profile',
      'Profile đã review',
      choices: purpose == 'GENERATION'
          ? const {
              'STANDARD_V1': 'Chuẩn OpenAI-compatible',
              'XINGCHI_RESPONSES_V1': 'Xingchi Responses',
            }
          : const {'STANDARD_V1': 'Chuẩn OpenAI-compatible'},
    ),
    const AiField(
      'bearer_mode',
      'Quy ước Bearer',
      choices: {
        'REQUIRED': 'Bắt buộc',
        'OPTIONAL': 'Tùy chọn theo hợp đồng',
        'PROHIBITED': 'Không được gửi',
      },
    ),
    const AiField(
      'credential_mode',
      'Khóa cho revision mới',
      choices: {
        'replace': 'Nhập khóa mới / rotation',
        'reuse': 'Dùng lại credential cùng đích',
      },
    ),
    const AiField(
      'bearer',
      'Bearer mới (không lưu trên trình duyệt)',
      type: 'secret',
      optional: true,
    ),
    const AiField(
      'vendor',
      'Giá trị vendor-auth mới',
      type: 'secret',
      optional: true,
    ),
    const AiField(
      'credential_id',
      'Credential ID để dùng lại',
      type: 'uuid',
      optional: true,
    ),
    const AiField('security_id', 'Security policy ID', type: 'uuid'),
    const AiField('security_version', 'Security policy version', type: 'int'),
    const AiField('security_sha256', 'Security policy SHA-256', type: 'hash'),
    const AiField('environment', 'Environment của policy'),
    if (purpose == 'GENERATION')
      const AiField(
        'chat_token_parameter',
        'Tham số token của Chat (chỉ khi dùng Chat)',
        optional: true,
        choices: {
          'max_completion_tokens': 'max_completion_tokens',
          'max_tokens': 'max_tokens',
        },
      ),
    if (purpose == 'EMBEDDING') ...const [
      AiField('embedding_space_id', 'Semantic space ID đã đăng ký'),
      AiField('dimensions', 'Số chiều', type: 'int'),
      AiField(
        'dimensions_mode',
        'Cách gửi dimensions',
        choices: {
          'EXPLICIT': 'Gửi dimensions tường minh',
          'NATIVE': 'Native đã được kiểm tra',
        },
      ),
    ],
    ...limitFields,
  ],
  'test' => const [
    AiField(
      'probe_kind',
      'Hợp đồng cần kiểm tra',
      choices: {
        'PLAN': 'Lộ trình PLAN',
        'GENERATE': 'Câu hỏi GENERATE',
        'EMBEDDING_SINGLE': 'Embedding đơn',
        'EMBEDDING_BATCH': 'Embedding batch',
      },
    ),
    AiField('budget_policy_id', 'Provider-test budget policy ID', type: 'uuid'),
    AiField('permit_id', 'Permit ID đã được operator cấp', type: 'uuid'),
    AiField('reservation_units', 'Reservation units tối đa', type: 'int'),
    AiField('deadline_seconds', 'Deadline (1–300 giây)', type: 'int'),
  ],
  'verify' => const [
    AiField(
      'security_id',
      'Signed acceptance security policy ID',
      type: 'uuid',
    ),
    AiField('security_version', 'Phiên bản policy', type: 'int'),
    AiField('security_sha256', 'Policy SHA-256', type: 'hash'),
    AiField('environment', 'Environment đã được operator cấp quyền'),
    AiField(
      'acceptance_id',
      'Acceptance grant ID trong signed policy',
      type: 'uuid',
    ),
  ],
  'create-config' => const [
    AiField('source_id', 'Operation config nguồn', type: 'uuid'),
    AiField(
      'generation_provider_id',
      'Generation revision ID',
      type: 'uuid',
      optional: true,
    ),
    AiField(
      'embedding_provider_id',
      'Embedding revision ID',
      type: 'uuid',
      optional: true,
    ),
    AiField(
      'execution_budget_id',
      'Execution budget policy ID',
      type: 'uuid',
      optional: true,
    ),
  ],
  'build' => const [
    AiField(
      'source_ids',
      'Source version IDs (mỗi dòng một UUID)',
      type: 'uuids',
    ),
    AiField('provider_id', 'Embedding provider revision ID', type: 'uuid'),
    AiField('check_id', 'Exact provider check ID', type: 'uuid'),
    AiField('budget_id', 'Ingestion budget policy ID', type: 'uuid'),
    AiField('permit_id', 'Ingestion permit ID', type: 'uuid'),
    AiField('deadline_seconds', 'Deadline (1–300 giây)', type: 'int'),
    AiField(
      'mode',
      'Chiến lược vector',
      choices: {
        'COPY_ONLY': 'Chỉ copy đã xác minh (0 provider calls)',
        'MIXED': 'Copy và embed phần thiếu',
        'EMBED_ALL': 'Embed toàn bộ',
      },
    ),
    AiField(
      'reuse_index_id',
      'Index gốc để tái sử dụng',
      type: 'uuid',
      optional: true,
    ),
    AiField(
      'equivalence_id',
      'Direct equivalence ID (nếu khác space)',
      type: 'uuid',
      optional: true,
    ),
  ],
  'validate-index' => const [
    AiField(
      'quality_evidence_ref',
      'Bằng chứng chấp nhận chất lượng retrieval',
    ),
    AiField(
      'retrieval_policy_sha256',
      'Retrieval policy SHA-256',
      type: 'hash',
    ),
  ],
  'bind-index' => const [
    AiField(
      'generation_verification_id',
      'Generation verification ID',
      type: 'uuid',
    ),
    AiField(
      'generation_verification_version',
      'Generation verification version',
      type: 'int',
    ),
    AiField(
      'generation_verification_sha256',
      'Generation verification SHA-256',
      type: 'hash',
    ),
    AiField(
      'embedding_verification_id',
      'Embedding verification ID',
      type: 'uuid',
    ),
    AiField(
      'embedding_verification_version',
      'Embedding verification version',
      type: 'int',
    ),
    AiField(
      'embedding_verification_sha256',
      'Embedding verification SHA-256',
      type: 'hash',
    ),
    AiField('source_config_id', 'Operation config nguồn', type: 'uuid'),
    AiField('generation_provider_id', 'Generation revision ID', type: 'uuid'),
    AiField('generation_check_id', 'Generation check ID', type: 'uuid'),
    AiField('generation_permit_id', 'Generation permit ID', type: 'uuid'),
    AiField('embedding_provider_id', 'Embedding revision ID', type: 'uuid'),
    AiField('embedding_check_id', 'Embedding check ID', type: 'uuid'),
    AiField('embedding_permit_id', 'Embedding permit ID', type: 'uuid'),
    AiField('execution_budget_id', 'Execution budget ID', type: 'uuid'),
    AiField(
      'equivalence_id',
      'Query/index equivalence ID',
      type: 'uuid',
      optional: true,
    ),
  ],
  _ => throw ArgumentError('Unsupported form'),
};
final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);
Map<String, dynamic> validateAiFields(
  List<AiField> fields,
  Map<String, String> values,
) {
  final result = <String, dynamic>{};
  for (final f in fields) {
    final v = (values[f.key] ?? '').trim();
    if (v.isEmpty) {
      if (!f.optional) {
        throw FormatException('Vui lòng nhập ${f.label.toLowerCase()}.');
      }
      continue;
    }
    if (f.choices != null && !f.choices!.containsKey(v)) {
      throw const FormatException('Lựa chọn không hợp lệ.');
    }
    if (f.type == 'uuid' && !_uuid.hasMatch(v)) {
      throw FormatException('${f.label}: cần UUID hợp lệ.');
    }
    if (f.type == 'hash' && !RegExp(r'^[a-f0-9]{64}$').hasMatch(v)) {
      throw FormatException('${f.label}: cần 64 ký tự hex.');
    }
    if (f.type == 'int' || f.type == 'double') {
      final n = num.tryParse(v);
      if (n == null ||
          !n.isFinite ||
          n <= 0 ||
          (f.type == 'int' && n != n.toInt())) {
        throw FormatException('${f.label}: cần số dương hợp lệ.');
      }
      result[f.key] = f.type == 'int' ? n.toInt() : n.toDouble();
    } else if (f.type == 'uuids') {
      final ids = v.split(RegExp(r'[\s,]+'));
      if (ids.length > 32 ||
          ids.any((id) => !_uuid.hasMatch(id)) ||
          ids.toSet().length != ids.length) {
        throw const FormatException('Cần 1–32 source UUID khác nhau.');
      }
      result[f.key] = ids;
    } else {
      result[f.key] = v;
    }
  }
  return result;
}
