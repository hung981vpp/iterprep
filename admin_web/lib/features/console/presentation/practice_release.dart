import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../auth/auth_providers.dart';
import '../console_providers.dart';

final releaseQuestionProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, id) {
      if (!ref.watch(consoleAllowedProvider('release'))) {
        throw StateError('Cần quyền chuyên gia.');
      }
      return ref.watch(consoleRepositoryProvider).detail('admin/questions/$id');
    }, retry: (n, e) => null);

class PracticeRelease extends ConsumerStatefulWidget {
  const PracticeRelease({super.key, required this.id});
  final String id;
  @override
  ConsumerState<PracticeRelease> createState() => _ReleaseState();
}

class _ReleaseState extends ConsumerState<PracticeRelease> {
  final reason = TextEditingController();
  final checks = <String, bool>{
    'key_confirmed': false,
    'source_checked': false,
    'family_checked': false,
    'semantic_correctness_confirmed': false,
    'grounding_checked': false,
    'distractors_checked': false,
  };
  final ratings = <String, int>{
    'relevance': 0,
    'clarity': 0,
    'distractor_quality': 0,
  };
  bool busy = false;
  String? error;

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AdminPage(
    eyebrow: 'CHUYÊN GIA NỘI DUNG · PHÁT HÀNH LUYỆN TẬP',
    title: 'Chuyên gia xác nhận phát hành luyện tập',
    subtitle: 'Kiểm tra đầy đủ câu hỏi, đáp án, nguồn tham khảo và các tiêu chí chất lượng trước khi duyệt cho luyện tập.',
    actions: [
      AdminButton(
        'Về chi tiết câu hỏi',
        secondary: true,
        leading: const Icon(LucideIcons.arrowLeft, size: 15),
        onPressed: () => context.go('/questions/${widget.id}'),
      ),
    ],
    children: [
      const FeedbackPanel(
        'Đúng định dạng chưa có nghĩa là nội dung đúng. Hãy kiểm tra câu hỏi, đáp án và nguồn trước khi xác nhận. Duyệt để luyện tập không tạo dữ liệu hiệu chuẩn và không cho phép dùng trong đánh giá chính thức.',
        title: 'Kiểm tra nội dung trước khi phát hành',
        tone: AdminNoticeTone.warning,
      ),
      if (error != null) AdminToastNotice(error!, tone: AdminNoticeTone.error),
      ...ref
          .watch(releaseQuestionProvider(widget.id))
          .when(
            loading: () => [
              const AdminSkeleton(label: 'Đang xác minh phiên bản…'),
            ],
            error: (e, s) => [
              FeedbackPanel(
                errorMessage(e),
                tone: AdminNoticeTone.error,
                onRetry: () =>
                    ref.invalidate(releaseQuestionProvider(widget.id)),
              ),
            ],
            data: (q) => [
              Paper(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AdminSectionHeader(
                      kicker: 'PHIÊN BẢN ĐANG KIỂM TRA',
                      title: 'Nội dung câu hỏi & nguồn dẫn chứng',
                      trailing: AdminStatusBadge(
                        'Lần sửa ${q['revision']}',
                        tone: AdminStatusTone.info,
                      ),
                    ),
                    AdminCodeBlock(
                      'Phiên bản ${q['version']} · Lần sửa ${q['revision']} · Mã kiểm tra nội dung ${q['content_hash']}',
                    ),
                    const SizedBox(height: AdminSpacing.lg),
                    Text(
                      q['stem'] as String,
                      style: AdminTypography.cardTitle(context)
                          .copyWith(fontSize: 16.5),
                    ),
                    if (q['code_snippet'] != null) ...[
                      const SizedBox(height: AdminSpacing.md),
                      AdminCodeBlock(
                        q['code_snippet'] as String,
                        label: 'ĐOẠN MÃ MINH HỌA',
                      ),
                    ],
                    const SizedBox(height: AdminSpacing.lg),
                    for (final o in q['options'] as List)
                      Container(
                        margin: const EdgeInsets.only(bottom: AdminSpacing.sm),
                        padding: const EdgeInsets.all(AdminSpacing.md),
                        decoration: BoxDecoration(
                          color: AdminColors.resolve(
                            context,
                            o['id'] == q['correct_option']
                                ? AdminColors.successSurface
                                : AdminColors.inputSurface,
                          ),
                          borderRadius: BorderRadius.circular(
                            AdminRadius.input,
                          ),
                          border: Border.all(
                            color: AdminColors.resolve(
                              context,
                              o['id'] == q['correct_option']
                                  ? AdminColors.successBorder
                                  : AdminColors.line,
                            ),
                          ),
                        ),
                        child: Text(
                          '${o['id']}: ${o['text']}',
                          style: AdminTypography.body(context),
                        ),
                      ),
                    const SizedBox(height: AdminSpacing.sm),
                    Container(
                      padding: const EdgeInsets.all(AdminSpacing.md),
                      decoration: BoxDecoration(
                        color: AdminColors.resolve(context, AdminColors.tint),
                        borderRadius: BorderRadius.circular(AdminRadius.input),
                      ),
                      child: Text(
                        'Đáp án: ${q['correct_option']} · ${q['explanation']}',
                        style: AdminTypography.bodyStrong(context),
                      ),
                    ),
                    if ((q['references'] as List? ?? []).isNotEmpty) ...[
                      const SizedBox(height: AdminSpacing.lg),
                      Text(
                        'NGUỒN THAM KHẢO',
                        style: AdminTypography.kicker(context),
                      ),
                      const SizedBox(height: AdminSpacing.sm),
                      for (final s in q['references'] as List? ?? [])
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            'Nguồn: ${s['title']} · ${s['locator']} · ${s['reference_url'] ?? s['chunk_id']}',
                            style: AdminTypography.caption(context)
                                .copyWith(fontSize: 13.5),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              Paper(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const AdminSectionHeader(
                      kicker: 'BƯỚC 1 · DANH MỤC KIỂM TRA',
                      title: 'Xác nhận đủ 6 tiêu chí bắt buộc',
                      subtitle: 'Bật toàn bộ các mục sau khi đã kiểm tra trực tiếp câu hỏi, đáp án và nguồn.',
                    ),
                    for (final e in {
                      'key_confirmed': 'Đã kiểm tra đáp án đúng',
                      'source_checked': 'Đã kiểm tra nguồn',
                      'family_checked': 'Đã kiểm tra nhóm câu hỏi',
                      'semantic_correctness_confirmed':
                          'Nội dung chính xác về chuyên môn',
                      'grounding_checked': 'Nội dung bám nguồn',
                      'distractors_checked': 'Các đáp án sai phù hợp và hợp lý',
                    }.entries)
                      AdminSwitch(
                        label: e.value,
                        value: checks[e.key]!,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => checks[e.key] = v),
                      ),
                  ],
                ),
              ),
              Paper(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const AdminSectionHeader(
                      kicker: 'BƯỚC 2 · ĐÁNH GIÁ & CĂN CỨ',
                      title: 'Chấm điểm chất lượng (1–4) và ghi căn cứ',
                    ),
                    for (final e in {
                      'relevance': 'Phù hợp',
                      'clarity': 'Rõ ràng',
                      'distractor_quality': 'Chất lượng các đáp án sai',
                    }.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AdminSpacing.md),
                        child: Wrap(
                          spacing: AdminSpacing.sm,
                          runSpacing: AdminSpacing.sm,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SizedBox(
                              width: 220,
                              child: Text(
                                e.value,
                                style: AdminTypography.bodyStrong(context),
                              ),
                            ),
                            for (var n = 1; n <= 4; n++)
                              AdminButton(
                                '${ratings[e.key] == n ? '✓ ' : ''}$n',
                                compact: true,
                                secondary: ratings[e.key] != n,
                                onPressed: busy
                                    ? null
                                    : () => setState(() => ratings[e.key] = n),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: AdminSpacing.sm),
                    LabeledField(
                      'Căn cứ chuyên gia',
                      controller: reason,
                      placeholder: 'Ghi nhận căn cứ xác minh đáp án, nguồn và tính phù hợp…',
                      maxLines: 4,
                      maxLength: 4000,
                      onChanged: (_) => setState(() {}),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AdminButton(
                        'Phát hành luyện tập',
                        busy: busy,
                        leading: const Icon(LucideIcons.send, size: 15),
                        onPressed:
                            checks.values.every((v) => v) &&
                                ratings.values.every((v) => v > 0) &&
                                reason.text.trim().isNotEmpty
                            ? () async {
                                final repo = ref.read(
                                  consoleRepositoryProvider,
                                );
                                final session = ref.read(adminSessionProvider);
                                if (await confirmAction(
                                          context,
                                          'Phát hành đúng phiên bản',
                                          'Máy chủ sẽ kiểm tra lại lần sửa, mã kiểm tra nội dung, nguồn và trạng thái. Thao tác này không duyệt câu hỏi cho đánh giá năng lực chính thức.',
                                          destructive: false,
                                        ) !=
                                        true ||
                                    !mounted) {
                                  return;
                                }

                                if (!identical(
                                      repo,
                                      ref.read(consoleRepositoryProvider),
                                    ) ||
                                    !identical(
                                      session,
                                      ref.read(adminSessionProvider),
                                    )) {
                                  return;
                                }
                                setState(() => busy = true);
                                try {
                                  await repo.command(
                                    'admin/questions/${widget.id}/practice-release',
                                    {
                                      'expected_revision': q['revision'],
                                      'expected_content_hash':
                                          q['content_hash'],
                                      'reason': reason.text.trim(),
                                      'rubric': {...checks, ...ratings},
                                    },
                                  );
                                  if (context.mounted &&
                                      identical(
                                        repo,
                                        ref.read(consoleRepositoryProvider),
                                      )) {
                                    context.go('/questions/${widget.id}');
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    setState(() => error = errorMessage(e));
                                  }
                                } finally {
                                  if (mounted) setState(() => busy = false);
                                }
                              }
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
    ],
  );
}
