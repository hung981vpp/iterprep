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
  AiField('pool_seconds', 'Thời gian chờ kết nối trống (giây)', type: 'double'),
  AiField('dns_seconds', 'Giới hạn DNS (giây)', type: 'double'),
  AiField('max_request_bytes', 'Dung lượng yêu cầu tối đa (byte)', type: 'int'),
  AiField(
    'max_response_bytes',
    'Dung lượng phản hồi tối đa (byte)',
    type: 'int',
  ),
  AiField(
    'max_header_bytes',
    'Dung lượng thông tin đầu (header) tối đa (byte)',
    type: 'int',
  ),
  AiField('max_json_depth', 'Độ sâu JSON tối đa', type: 'int'),
  AiField('max_json_items', 'Số phần tử JSON tối đa', type: 'int'),
  AiField('max_concurrency', 'Số yêu cầu đồng thời tối đa', type: 'int'),
  AiField('max_dns_addresses', 'Số địa chỉ DNS tối đa', type: 'int'),
  AiField(
    'max_embedding_batch',
    'Số văn bản tối đa mỗi lần xử lý',
    type: 'int',
  ),
];
List<AiField> aiFormFields(String mode, String purpose) => switch (mode) {
  'create-provider' => [
    const AiField(
      'data_scope',
      'Phạm vi dữ liệu',
      optional: true,
      choices: {
        'TEST': 'Thử nghiệm — chỉ dùng dữ liệu mô phỏng trong môi trường riêng',
        'OPERATIONAL': 'Vận hành — cần bằng chứng kiểm tra với dịch vụ thật',
      },
    ),
    const AiField('base_url', 'Địa chỉ dịch vụ (HTTPS)'),
    const AiField('model', 'Tên mô hình AI (đúng tên nhà cung cấp)'),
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
      'Cấu hình giao thức đã được duyệt',
      choices: purpose == 'GENERATION'
          ? const {
              'STANDARD_V1': 'Chuẩn OpenAI-compatible',
              'XINGCHI_RESPONSES_V1': 'Xingchi Responses',
            }
          : const {'STANDARD_V1': 'Chuẩn OpenAI-compatible'},
    ),
    const AiField(
      'bearer_mode',
      'Cách gửi khóa truy cập (Bearer)',
      choices: {
        'REQUIRED': 'Bắt buộc',
        'OPTIONAL': 'Tùy chọn theo hợp đồng',
        'PROHIBITED': 'Không được gửi',
      },
    ),
    const AiField(
      'credential_mode',
      'Khóa truy cập cho phiên bản mới',
      choices: {
        'replace': 'Thay bằng khóa mới',
        'reuse': 'Dùng lại khóa cho cùng địa chỉ dịch vụ',
      },
    ),
    const AiField(
      'bearer',
      'Khóa truy cập mới (không lưu trên trình duyệt)',
      type: 'secret',
      optional: true,
    ),
    const AiField(
      'vendor',
      'Khóa xác thực riêng của nhà cung cấp (vendor-auth)',
      type: 'secret',
      optional: true,
    ),
    const AiField(
      'credential_id',
      'Mã khóa truy cập muốn dùng lại',
      type: 'uuid',
      optional: true,
    ),
    const AiField('security_id', 'Mã bộ quy tắc bảo mật', type: 'uuid'),
    const AiField(
      'security_version',
      'Phiên bản bộ quy tắc bảo mật',
      type: 'int',
    ),
    const AiField(
      'security_sha256',
      'Mã kiểm tra bộ quy tắc bảo mật (SHA-256)',
      type: 'hash',
    ),
    const AiField('environment', 'Môi trường áp dụng quy tắc'),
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
      AiField(
        'embedding_space_id',
        'Mã không gian biểu diễn văn bản đã đăng ký',
      ),
      AiField('dimensions', 'Số chiều', type: 'int'),
      AiField(
        'dimensions_mode',
        'Cách gửi số chiều của dữ liệu',
        choices: {
          'EXPLICIT': 'Gửi kèm số chiều đã chọn',
          'NATIVE': 'Dùng số chiều mặc định đã được kiểm tra',
        },
      ),
    ],
    ...limitFields,
  ],
  'test' => const [
    AiField(
      'probe_kind',
      'Loại tác vụ cần kiểm tra',
      choices: {
        'PLAN': 'Tạo lộ trình học',
        'GENERATE': 'Tạo câu hỏi',
        'EMBEDDING_SINGLE': 'Xử lý một văn bản',
        'EMBEDDING_BATCH': 'Xử lý một nhóm văn bản',
      },
    ),
    AiField(
      'budget_policy_id',
      'Mã ngân sách kiểm tra dịch vụ AI',
      type: 'uuid',
    ),
    AiField('permit_id', 'Mã giấy phép do người vận hành cấp', type: 'uuid'),
    AiField(
      'reservation_units',
      'Số đơn vị sử dụng tối đa được giữ chỗ',
      type: 'int',
    ),
    AiField(
      'deadline_seconds',
      'Thời gian hoàn thành tối đa (1–300 giây)',
      type: 'int',
    ),
  ],
  'verify' => const [
    AiField(
      'security_id',
      'Mã bộ quy tắc bảo mật có chữ ký xác nhận',
      type: 'uuid',
    ),
    AiField('security_version', 'Phiên bản bộ quy tắc', type: 'int'),
    AiField(
      'security_sha256',
      'Mã kiểm tra bộ quy tắc (SHA-256)',
      type: 'hash',
    ),
    AiField('environment', 'Môi trường đã được người vận hành cấp quyền'),
    AiField(
      'acceptance_id',
      'Mã quyền chấp nhận trong bộ quy tắc đã ký',
      type: 'uuid',
    ),
  ],
  'create-config' => const [
    AiField('source_id', 'Mã cấu hình gốc', type: 'uuid'),
    AiField(
      'generation_provider_id',
      'Mã phiên bản dịch vụ tạo nội dung',
      type: 'uuid',
      optional: true,
    ),
    AiField(
      'embedding_provider_id',
      'Mã phiên bản dịch vụ tìm kiếm ngữ nghĩa',
      type: 'uuid',
      optional: true,
    ),
    AiField(
      'execution_budget_id',
      'Mã ngân sách vận hành AI',
      type: 'uuid',
      optional: true,
    ),
  ],
  'build' => const [
    AiField(
      'source_ids',
      'Mã phiên bản tài liệu (mỗi dòng một UUID)',
      type: 'uuids',
    ),
    AiField('provider_id', 'Mã phiên bản dịch vụ xử lý văn bản', type: 'uuid'),
    AiField(
      'check_id',
      'Mã kết quả kiểm tra của đúng phiên bản dịch vụ',
      type: 'uuid',
    ),
    AiField('budget_id', 'Mã ngân sách nhập tài liệu', type: 'uuid'),
    AiField('permit_id', 'Mã giấy phép nhập tài liệu', type: 'uuid'),
    AiField(
      'deadline_seconds',
      'Thời gian hoàn thành tối đa (1–300 giây)',
      type: 'int',
    ),
    AiField(
      'mode',
      'Cách tạo dữ liệu tìm kiếm',
      choices: {
        'COPY_ONLY': 'Chỉ dùng lại dữ liệu đã xác minh (không gọi dịch vụ AI)',
        'MIXED': 'Dùng lại dữ liệu đã có, xử lý phần còn thiếu',
        'EMBED_ALL': 'Xử lý lại toàn bộ văn bản',
      },
    ),
    AiField(
      'reuse_index_id',
      'Mã bộ dữ liệu tìm kiếm muốn dùng lại',
      type: 'uuid',
      optional: true,
    ),
    AiField(
      'equivalence_id',
      'Mã xác nhận tương đương trực tiếp (nếu khác không gian biểu diễn)',
      type: 'uuid',
      optional: true,
    ),
  ],
  'validate-index' => const [
    AiField('quality_evidence_ref', 'Bằng chứng đã duyệt chất lượng tìm kiếm'),
    AiField(
      'retrieval_policy_sha256',
      'Mã kiểm tra quy tắc tìm kiếm (SHA-256)',
      type: 'hash',
    ),
  ],
  'bind-index' => const [
    AiField(
      'generation_verification_id',
      'Mã xác minh dịch vụ tạo nội dung',
      type: 'uuid',
    ),
    AiField(
      'generation_verification_version',
      'Phiên bản xác minh dịch vụ tạo nội dung',
      type: 'int',
    ),
    AiField(
      'generation_verification_sha256',
      'Mã kiểm tra xác minh dịch vụ tạo nội dung (SHA-256)',
      type: 'hash',
    ),
    AiField(
      'embedding_verification_id',
      'Mã xác minh dịch vụ xử lý văn bản',
      type: 'uuid',
    ),
    AiField(
      'embedding_verification_version',
      'Phiên bản xác minh dịch vụ xử lý văn bản',
      type: 'int',
    ),
    AiField(
      'embedding_verification_sha256',
      'Mã kiểm tra xác minh dịch vụ xử lý văn bản (SHA-256)',
      type: 'hash',
    ),
    AiField('source_config_id', 'Mã cấu hình gốc', type: 'uuid'),
    AiField(
      'generation_provider_id',
      'Mã phiên bản dịch vụ tạo nội dung',
      type: 'uuid',
    ),
    AiField(
      'generation_check_id',
      'Mã kết quả kiểm tra dịch vụ tạo nội dung',
      type: 'uuid',
    ),
    AiField('generation_permit_id', 'Mã giấy phép tạo nội dung', type: 'uuid'),
    AiField(
      'embedding_provider_id',
      'Mã phiên bản dịch vụ tìm kiếm ngữ nghĩa',
      type: 'uuid',
    ),
    AiField(
      'embedding_check_id',
      'Mã kết quả kiểm tra dịch vụ xử lý văn bản',
      type: 'uuid',
    ),
    AiField('embedding_permit_id', 'Mã giấy phép xử lý văn bản', type: 'uuid'),
    AiField('execution_budget_id', 'Mã ngân sách thực thi', type: 'uuid'),
    AiField(
      'equivalence_id',
      'Mã xác nhận tương đương giữa truy vấn và dữ liệu tìm kiếm',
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
      throw FormatException(
        '${f.label}: cần mã định danh đúng định dạng UUID.',
      );
    }
    if (f.type == 'hash' && !RegExp(r'^[a-f0-9]{64}$').hasMatch(v)) {
      throw FormatException('${f.label}: cần 64 ký tự gồm số 0–9 và chữ a–f.');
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
        throw const FormatException(
          'Nhập từ 1 đến 32 mã tài liệu khác nhau, đúng định dạng UUID.',
        );
      }
      result[f.key] = ids;
    } else {
      result[f.key] = v;
    }
  }
  return result;
}
