import '../../auth/auth_providers.dart';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/admin_widgets.dart';
import '../console_providers.dart';

final releaseQuestionProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, id) {
      if (!ref.watch(consoleAllowedProvider('release'))) {
        throw StateError('Expert required');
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
    title: 'Chuyên gia xác nhận phát hành luyện tập',
    children: [
      const Paper(
        child: Text(
          'Phê duyệt cấu trúc không chứng minh nội dung đúng. Xem đầy đủ câu hỏi, đáp án và nguồn trước khi xác nhận. Phát hành luyện tập không tạo calibration và không mở quyền đánh giá chính thức.',
        ),
      ),
      if (error != null) FeedbackPanel(error!),
      ...ref
          .watch(releaseQuestionProvider(widget.id))
          .when(
            loading: () => [const Text('Đang xác minh phiên bản…')],
            error: (e, s) => [
              FeedbackPanel(
                errorMessage(e),
                onRetry: () =>
                    ref.invalidate(releaseQuestionProvider(widget.id)),
              ),
            ],
            data: (q) => [
              Text(
                'Phiên bản ${q['version']} · revision ${q['revision']} · hash ${q['content_hash']}',
              ),
              Text(q['stem'] as String),
              if (q['code_snippet'] != null) Text(q['code_snippet'] as String),
              for (final o in q['options'] as List)
                Text('${o['id']}: ${o['text']}'),
              Text('Đáp án: ${q['correct_option']} · ${q['explanation']}'),
              for (final s in q['references'] as List? ?? [])
                Text(
                  'Nguồn: ${s['title']} · ${s['locator']} · ${s['reference_url'] ?? s['chunk_id']}',
                ),
              for (final e in {
                'key_confirmed': 'Đã kiểm tra đáp án đúng',
                'source_checked': 'Đã kiểm tra nguồn',
                'family_checked': 'Đã kiểm tra họ câu hỏi',
                'semantic_correctness_confirmed': 'Nội dung đúng về ngữ nghĩa',
                'grounding_checked': 'Nội dung bám nguồn',
                'distractors_checked': 'Phương án nhiễu phù hợp',
              }.entries)
                Row(
                  children: [
                    CupertinoSwitch(
                      value: checks[e.key]!,
                      onChanged: busy
                          ? null
                          : (v) => setState(() => checks[e.key] = v),
                    ),
                    Expanded(child: Text(e.value)),
                  ],
                ),
              for (final e in {
                'relevance': 'Phù hợp',
                'clarity': 'Rõ ràng',
                'distractor_quality': 'Chất lượng phương án nhiễu',
              }.entries)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(e.value),
                    for (var n = 1; n <= 4; n++)
                      CupertinoButton(
                        onPressed: busy
                            ? null
                            : () => setState(() => ratings[e.key] = n),
                        child: Text('${ratings[e.key] == n ? '✓ ' : ''}$n'),
                      ),
                  ],
                ),
              LabeledField(
                'Căn cứ chuyên gia',
                controller: reason,
                maxLines: 4,
                maxLength: 4000,
                onChanged: (_) => setState(() {}),
              ),
              AdminButton(
                'Phát hành luyện tập',
                busy: busy,
                onPressed:
                    checks.values.every((v) => v) &&
                        ratings.values.every((v) => v > 0) &&
                        reason.text.trim().isNotEmpty
                    ? () async {
                        final repo = ref.read(consoleRepositoryProvider);
                        final session = ref.read(adminSessionProvider);
                        if (await confirmAction(
                                  context,
                                  'Phát hành đúng phiên bản',
                                  'Máy chủ kiểm tra lại revision, hash, nguồn và trạng thái. Không tự phê duyệt cho assessment.',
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
                              'expected_content_hash': q['content_hash'],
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
                          if (mounted) setState(() => error = errorMessage(e));
                        } finally {
                          if (mounted) setState(() => busy = false);
                        }
                      }
                    : null,
              ),
            ],
          ),
    ],
  );
}
