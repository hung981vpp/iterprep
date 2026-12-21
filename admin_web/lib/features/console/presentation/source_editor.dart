import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';

import '../../../core/theme/admin_theme.dart';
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

  Widget _field(String key, String label, {int maxLines = 1}) => LabeledField(
    label,
    controller: fields[key]!,
    enabled: !busy,
    maxLines: maxLines,
  );

  @override
  Widget build(BuildContext context) => AdminPage(
    eyebrow: 'CHUYÊN GIA NỘI DUNG · NHẬP NGUỒN TRI THỨC',
    title: 'Nhập nguồn văn bản có chỉ mục',
    subtitle: 'Khai báo đầy đủ giấy phép sử dụng, phạm vi áp dụng, nội dung Markdown và cấu hình chỉ mục Embedding do operator cấp.',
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
        const FeedbackPanel(
          'Chỉ nhập văn bản/Markdown có quyền sử dụng. Cần provider Embedding, policy, permit, quota và storage đủ điều kiện trên máy chủ. Không có giá trị vận hành mặc định. Không gọi provider từ trình duyệt.',
          title: 'Điều kiện nhập nguồn có chỉ mục',
          tone: AdminNoticeTone.warning,
        ),
        Paper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AdminSectionHeader(
                kicker: 'PHẦN 1 · XUẤT XỨ & BẢN QUYỀN',
                title: 'Thông tin nguồn tài liệu',
              ),
              _field('title', 'Tiêu đề'),
              _field('origin_uri', 'URL gốc HTTPS (không bắt buộc)'),
              _field('license_note', 'Giấy phép / ghi chú sử dụng'),
              _field('usage_evidence', 'Bằng chứng quyền sử dụng'),
            ],
          ),
        ),
        Paper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AdminSectionHeader(
                kicker: 'PHẦN 2 · PHẠM VI GẮN KẾT',
                title: 'Kỹ năng, khung năng lực và công nghệ',
              ),
              _field('skill_ids', 'Skill IDs, phân cách bằng dấu phẩy'),
              _field('framework_ids', 'Framework IDs, phân cách bằng dấu phẩy'),
              _field(
                'levels',
                'Levels: INTERN / FRESHER / JUNIOR, phân cách bằng dấu phẩy',
              ),
              _field('technologies', 'Mã công nghệ, phân cách bằng dấu phẩy'),
            ],
          ),
        ),
        Paper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AdminSectionHeader(
                kicker: 'PHẦN 3 · NỘI DUNG & CHUNKING',
                title: 'Tài liệu Markdown và tham số tách đoạn',
              ),
              _field('text', 'Nội dung Markdown', maxLines: 6),
              _field('chunk_version', 'Phiên bản chunking'),
              _field('size_chars', 'Số ký tự / đoạn (100–12000)'),
              _field('overlap_chars', 'Ký tự chồng lấp (0–1000)'),
            ],
          ),
        ),
        Paper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AdminSectionHeader(
                kicker: 'PHẦN 4 · CẤU HÌNH INGESTION',
                title: 'Thông số dựng chỉ mục Embedding (JSON)',
                subtitle: 'Không có giá trị mặc định. Điền chính xác tham số do operator cấp.',
              ),
              _field(
                'build',
                'IngestionBuild JSON: provider_id, check_id, budget_id, permit_id, deadline_seconds, index_key, mode=EMBED_ALL',
                maxLines: 6,
              ),
            ],
          ),
        ),
        if (error != null)
          AdminToastNotice(
            error!,
            tone: submitted ? AdminNoticeTone.success : AdminNoticeTone.error,
          ),
        Wrap(
          spacing: AdminSpacing.md,
          runSpacing: AdminSpacing.md,
          children: [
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
                          'Thao tác có thể sử dụng quota Embedding do operator cấp. Chỉ tiếp tục khi đã được phép.',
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
