import '../../auth/auth_providers.dart';

import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/admin_widgets.dart';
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
  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AdminPage(
    title: 'Nhập nguồn văn bản có chỉ mục',
    children: [
      if (!ref.watch(consoleAllowedProvider('sources')))
        const FeedbackPanel('Chỉ Chuyên gia được nhập nguồn.')
      else ...[
        const Paper(
          child: Text(
            'Chỉ nhập văn bản/Markdown có quyền sử dụng. Cần provider Embedding, policy, permit, quota và storage đủ điều kiện trên máy chủ. Không có giá trị vận hành mặc định. Không gọi provider từ trình duyệt.',
          ),
        ),
        for (final entry in {
          'title': 'Tiêu đề',
          'origin_uri': 'URL gốc HTTPS (không bắt buộc)',
          'license_note': 'Giấy phép / ghi chú sử dụng',
          'usage_evidence': 'Bằng chứng quyền sử dụng',
          'skill_ids': 'Skill IDs, phân cách bằng dấu phẩy',
          'framework_ids': 'Framework IDs, phân cách bằng dấu phẩy',
          'levels':
              'Levels: INTERN / FRESHER / JUNIOR, phân cách bằng dấu phẩy',
          'technologies': 'Mã công nghệ, phân cách bằng dấu phẩy',
          'text': 'Nội dung Markdown',
          'chunk_version': 'Phiên bản chunking',
          'size_chars': 'Số ký tự / đoạn (100–12000)',
          'overlap_chars': 'Ký tự chồng lấp (0–1000)',
          'build': 'IngestionBuild JSON: provider_id, check_id, budget_id, permit_id, deadline_seconds, index_key, mode=EMBED_ALL',
        }.entries)
          LabeledField(
            entry.value,
            controller: fields[entry.key]!,
            enabled: !busy,
            maxLines: ['text', 'build'].contains(entry.key) ? 6 : 1,
          ),
        if (error != null) FeedbackPanel(error!),
        AdminButton(
          'Xác nhận gửi nhập nguồn',
          busy: busy,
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
                  for (final k in ['title', 'license_note', 'usage_evidence'])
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
              setState(
                () => error = 'Kiểm tra các trường số và JSON cấu hình.',
              );
              return;
            }
            final repository = ref.read(consoleRepositoryProvider);
            final session = ref.read(adminSessionProvider);
            if (await confirmAction(
                      context,
                      'Nhập nguồn',
                      'Thao tác có thể sử dụng quota Embedding do operator cấp. Chỉ tiếp tục khi đã được phép.',
                    ) !=
                    true ||
                !mounted) {
              return;
            }

            if (!identical(repository, ref.read(consoleRepositoryProvider)) ||
                !identical(session, ref.read(adminSessionProvider))) {
              return;
            }
            setState(() {
              busy = true;
              error = null;
            });
            try {
              final result = await repository.command(
                'knowledge/indexed-sources',
                payload,
              );
              if (!context.mounted ||
                  !identical(repository, ref.read(consoleRepositoryProvider))) {
                return;
              }
              ref.invalidate(consolePageProvider);
              setState(
                () => error =
                    'Đã tiếp nhận. ID: ${result['id'] ?? result['source_id'] ?? 'xem danh sách nguồn'}. Chỉ kích hoạt khi máy chủ xác minh đủ điều kiện.',
              );
            } catch (e) {
              if (mounted) setState(() => error = errorMessage(e));
            } finally {
              if (mounted) setState(() => busy = false);
            }
          },
        ),
        AdminButton(
          'Về nguồn tri thức',
          secondary: true,
          onPressed: () => context.go('/sources'),
        ),
      ],
    ],
  );
}
