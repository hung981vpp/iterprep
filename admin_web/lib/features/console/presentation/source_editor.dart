import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';

import '../../../shared/widgets/admin_widgets.dart';
import '../../auth/auth_providers.dart';
import '../console_providers.dart';

class SourceEditor extends ConsumerStatefulWidget {
  const SourceEditor({super.key});
  @override
  ConsumerState<SourceEditor> createState() => _SourceEditorState();
}

class _SourceEditorState extends ConsumerState<SourceEditor> {
  final fields = {
    for (final k in [
      'title',
      'origin_uri',
      'license_note',
      'usage_evidence',
      'skill_ids',
      'framework_ids',
      'levels',
      'technologies',
      'text',
      'chunk_version',
      'size_chars',
      'overlap_chars',
      'build',
    ])
      k: TextEditingController(),
  };
  bool busy = false;
  String? error;
  bool submitted = false;

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(
    String key,
    String label, {
    int maxLines = 1,
    String? placeholder,
    String? helper,
  }) => LabeledField(
    label,
    controller: fields[key]!,
    fieldKey: ValueKey('source-field-$key'),
    enabled: !busy,
    maxLines: maxLines,
    minLines: maxLines > 1 ? 6 : null,
    placeholder: placeholder,
    helper: helper,
  );

  @override
  Widget build(BuildContext context) => AdminEditorPage(
    icon: LucideIcons.bookOpen,
    summary:
        'Nguồn tri thức giúp trợ lý tìm tài liệu và dẫn chứng cho câu trả lời.',
    notes: const [
      'Chỉ nhập nội dung có quyền sử dụng và giữ thông tin xuất xứ.',
      'Thao tác nhập có thể dùng hạn mức xử lý văn bản. Kiểm tra cấu hình trước khi gửi.',
    ],
    title: 'Nhập nguồn tri thức',
    subtitle:
        'Thêm tài liệu Markdown, khai báo quyền sử dụng và phạm vi kiến thức.',
    actions: [
      AdminButton(
        'Về nguồn tri thức',
        secondary: true,
        leading: const Icon(LucideIcons.arrowLeft, size: 15),
        onPressed: () => context.go('/sources'),
      ),
    ],
    children: [
      if (!ref.watch(consoleAllowedProvider('sources')))
        const FeedbackPanel(
          'Chỉ Chuyên gia được nhập nguồn.',
          tone: AdminNoticeTone.warning,
        )
      else ...[
        AdminFormGrid(
          minColumnWidth: 440,
          children: [
            Paper(
              title: const Text('Thông tin nguồn tài liệu'),
              description: const Text('Xuất xứ và quyền sử dụng nội dung.'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _field('title', 'Tiêu đề', placeholder: 'Tên tài liệu'),
                  _field(
                    'origin_uri',
                    'URL gốc HTTPS (không bắt buộc)',
                    placeholder: 'https://...',
                    helper: 'Đường dẫn tới tài liệu gốc, nếu có.',
                  ),
                  _field(
                    'license_note',
                    'Giấy phép / ghi chú sử dụng',
                    placeholder: 'Giấy phép hoặc điều khoản cho phép sử dụng',
                  ),
                  _field(
                    'usage_evidence',
                    'Bằng chứng quyền sử dụng',
                    placeholder: 'Tham chiếu xác nhận quyền sử dụng',
                  ),
                ],
              ),
            ),
            Paper(
              title: const Text('Phạm vi kiến thức'),
              description: const Text(
                'Liên kết tài liệu với danh mục hiện có.',
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _field(
                    'skill_ids',
                    'Kỹ năng',
                    placeholder: 'Mã kỹ năng',
                    helper: 'Nhiều ID phân cách bằng dấu phẩy.',
                  ),
                  _field(
                    'framework_ids',
                    'Khung năng lực',
                    placeholder: 'Mã khung năng lực',
                    helper: 'Nhiều ID phân cách bằng dấu phẩy.',
                  ),
                  _field(
                    'levels',
                    'Cấp độ',
                    placeholder: 'INTERN, FRESHER, JUNIOR',
                    helper: 'Chỉ nhập các cấp độ được phép áp dụng.',
                  ),
                  _field(
                    'technologies',
                    'Công nghệ',
                    placeholder: 'Mã công nghệ',
                    helper: 'Nhiều mã phân cách bằng dấu phẩy.',
                  ),
                ],
              ),
            ),
          ],
        ),
        AdminFormGrid(
          minColumnWidth: 440,
          children: [
            Paper(
              title: const Text('Nội dung tài liệu'),
              description: const Text('Văn bản Markdown và cách tách đoạn.'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _field(
                    'text',
                    'Nội dung Markdown',
                    maxLines: 10,
                    placeholder: '# Tiêu đề tài liệu\n\nNội dung…',
                  ),
                  AdminFormGrid(
                    maxColumns: 3,
                    minColumnWidth: 150,
                    children: [
                      _field('chunk_version', 'Phiên bản cách tách đoạn'),
                      _field(
                        'size_chars',
                        'Ký tự / đoạn',
                        helper: '100–12000 ký tự',
                      ),
                      _field(
                        'overlap_chars',
                        'Số ký tự lặp giữa hai đoạn',
                        helper: '0–1000 ký tự',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Paper(
              title: const Text('Cấu hình chỉ mục'),
              description: const Text(
                'Dùng cấu hình xử lý văn bản do người vận hành cấp.',
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _field(
                    'build',
                    'Cấu hình nhập tài liệu (JSON)',
                    maxLines: 10,
                    placeholder:
                        '{\n  "provider_id": "…",\n  "check_id": "…"\n}',
                    helper: 'Dán JSON do người vận hành cấp. Giữ nguyên các khóa provider_id, check_id, budget_id, permit_id, deadline_seconds, index_key và mode=EMBED_ALL.',
                  ),
                  const FeedbackPanel(
                    'Chỉ nhập tài liệu có quyền sử dụng. Máy chủ phải có dịch vụ xử lý văn bản, quy tắc, giấy phép, hạn mức và kho lưu trữ hợp lệ. Cần người vận hành cấp đủ cấu hình; trình duyệt không gọi dịch vụ AI trực tiếp.',
                    title: 'Điều kiện nhập nguồn có chỉ mục',
                    tone: AdminNoticeTone.warning,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (error != null)
          AdminToastNotice(
            error!,
            tone: submitted ? AdminNoticeTone.success : AdminNoticeTone.error,
          ),
        AdminEditorActions(
          children: [
            AdminButton(
              'Hủy',
              secondary: true,
              onPressed: busy ? null : () => context.go('/sources'),
            ),
            AdminButton(
              'Xác nhận gửi nhập nguồn',
              busy: busy,
              leading: const Icon(LucideIcons.upload, size: 15),
              onPressed: () async {
                Map<String, dynamic> payload;
                try {
                  String v(String k) => fields[k]!.text.trim();
                  List<String> list(String k) =>
                      v(k)
                          .split(',')
                          .map((x) => x.trim())
                          .where((x) => x.isNotEmpty)
                          .toList();
                  payload = {
                    'source': {
                      for (final k in [
                        'title',
                        'license_note',
                        'usage_evidence',
                      ])
                        k: v(k),
                      'origin_uri': v('origin_uri').isEmpty
                          ? null
                          : v('origin_uri'),
                      for (final k in [
                        'skill_ids',
                        'framework_ids',
                        'levels',
                        'technologies',
                      ])
                        k: list(k),
                      'content_type': 'text/markdown',
                      'text': fields['text']!.text,
                      'chunking': {
                        'version': v('chunk_version'),
                        'size_chars': int.parse(v('size_chars')),
                        'overlap_chars': int.parse(v('overlap_chars')),
                      },
                    },
                    'build': jsonDecode(v('build')),
                  };
                } catch (_) {
                  setState(() {
                    submitted = false;
                    error = 'Kiểm tra các trường số và JSON cấu hình.';
                  });
                  return;
                }
                final repository = ref.read(consoleRepositoryProvider);
                final session = ref.read(adminSessionProvider);
                if (await confirmAction(
                          context,
                          'Nhập nguồn',
                          'Thao tác có thể sử dụng hạn mức xử lý văn bản đã được cấp. Chỉ tiếp tục khi được người vận hành cho phép.',
                          destructive: false,
                        ) !=
                        true ||
                    !mounted) {
                  return;
                }

                if (!identical(
                      repository,
                      ref.read(consoleRepositoryProvider),
                    ) ||
                    !identical(session, ref.read(adminSessionProvider))) {
                  return;
                }
                setState(() {
                  busy = true;
                  submitted = false;
                  error = null;
                });
                try {
                  final result = await repository.command(
                    'knowledge/indexed-sources',
                    payload,
                  );
                  if (!context.mounted ||
                      !identical(
                        repository,
                        ref.read(consoleRepositoryProvider),
                      )) {
                    return;
                  }
                  ref.invalidate(consolePageProvider);
                  setState(() {
                    submitted = true;
                    error =
                        'Đã tiếp nhận. ID: ${result['id'] ?? result['source_id'] ?? 'xem danh sách nguồn'}. Chỉ kích hoạt khi máy chủ xác minh đủ điều kiện.';
                  });
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      submitted = false;
                      error = errorMessage(e);
                    });
                  }
                } finally {
                  if (mounted) setState(() => busy = false);
                }
              },
            ),
          ],
        ),
      ],
    ],
  );
}
