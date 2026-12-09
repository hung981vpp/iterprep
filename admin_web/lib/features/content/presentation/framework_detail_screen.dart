import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/admin_widgets.dart';
import '../../auth/account_provider.dart';
import '../content_providers.dart';
import '../domain/content_models.dart';
import 'content_commands.dart';
import 'target_fields.dart';

class FrameworkDetailScreen extends ConsumerWidget {
  const FrameworkDetailScreen({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(frameworkProvider(id))
      .when(
        skipLoadingOnRefresh: false,
        loading: () => const AdminPage(
          title: 'Khung năng lực',
          children: [Text('Đang tải khung…')],
        ),
        error: (e, _) => AdminPage(
          title: 'Khung năng lực',
          children: [
            FeedbackPanel(
              errorMessage(e),
              onRetry: () => ref.invalidate(frameworkProvider(id)),
            ),
          ],
        ),
        data: (f) => _FrameworkEditor(
          key: ValueKey('${f.id}:${f.revision}:${f.status}'),
          frame: f,
        ),
      );
}

class _FrameworkEditor extends ConsumerStatefulWidget {
  const _FrameworkEditor({super.key, required this.frame});
  final ContentFramework frame;
  @override
  ConsumerState<_FrameworkEditor> createState() => _FrameworkEditorState();
}

class _FrameworkEditorState extends ConsumerState<_FrameworkEditor> {
  late final targets = [
    for (final t in widget.frame.skills)
      TargetDraft(t.skillId, t.name, initial: t),
  ];
  final note = TextEditingController();
  String? validation;
  bool requestedCheck = false, dirty = false;
  @override
  void dispose() {
    for (final t in targets) {
      t.dispose();
    }
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.frame, action = ref.watch(contentCommandsProvider);
    final catalog = ref.watch(catalogProvider(CatalogKind.skill));
    final canPublish =
        ref.watch(adminAccountProvider).asData?.value?.canPublish ?? false;
    final report = requestedCheck ? ref.watch(publicationProvider(f.id)) : null;
    return AdminPage(
      title: f.role,
      subtitle:
          '${levelLabels[f.level]} · ${f.technologyName} · Phiên bản ${f.version} · ${statusLabels[f.status]} · Lần sửa ${f.revision}',
      actions: [
        AdminButton(
          'Về danh sách',
          secondary: true,
          onPressed: action.busy ? null : () => context.go('/frameworks'),
        ),
        AdminButton(
          'Tải lại khung',
          secondary: true,
          onPressed: action.busy
              ? null
              : () async {
                  if (await confirmAction(
                    context,
                    'Tải lại khung?',
                    'Nội dung chưa lưu trong biểu mẫu sẽ được bỏ.',
                  )) {
                    ref.invalidate(frameworkProvider(f.id));
                    ref.invalidate(catalogProvider(CatalogKind.skill));
                  }
                },
        ),
      ],
      children: [
        if (!f.draft)
          Paper(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Nội dung đã công bố được giữ nguyên. Sao chép để tạo phiên bản mới.',
                ),
                if (f.approvalNote != null) ...[
                  const SizedBox(height: 12),
                  Text('Ghi chú duyệt: ${f.approvalNote}'),
                ],
                if (f.publishedAt != null) ...[
                  const SizedBox(height: 8),
                  Text('Công bố: ${f.publishedAt}'),
                ],
              ],
            ),
          ),
        if (catalog.hasError)
          FeedbackPanel(
            errorMessage(catalog.error!),
            onRetry: () => ref.invalidate(catalogProvider(CatalogKind.skill)),
          ),
        TargetFields(
          targets: targets,
          skills: catalog.asData?.value ?? [],
          enabled: f.draft && !action.busy,
          onChanged: () => setState(() => dirty = true),
          onAdd: (s) => setState(() {
            targets.add(TargetDraft(s.id, s.name));
            dirty = true;
          }),
          onRemove: (t) => setState(() {
            targets.remove(t);
            t.dispose();
            dirty = true;
          }),
        ),
        const SizedBox(height: 20),
        if (validation ?? action.error case final error?) FeedbackPanel(error),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (f.draft)
              AdminButton(
                'Lưu kỹ năng',
                busy: action.busy,
                onPressed: () async {
                  final values = targets.map((t) => t.parse()).toList();
                  if (values.any((t) => t == null)) {
                    setState(
                      () => validation = 'Nhập trọng số dương và mức mục tiêu hữu hạn cho từng kỹ năng.',
                    );
                    return;
                  }
                  setState(() => validation = null);
                  await ref
                      .read(contentCommandsProvider.notifier)
                      .update(f, values.cast<SkillTarget>());
                },
              ),
            AdminButton(
              'Sao chép phiên bản',
              secondary: true,
              onPressed: action.busy
                  ? null
                  : () async {
                      if (!await confirmAction(
                        context,
                        'Sao chép khung?',
                        'Tạo bản nháp mới từ nội dung đã lưu. Thay đổi chưa lưu sẽ không được sao chép.',
                      )) {
                        return;
                      }
                      final created = await ref
                          .read(contentCommandsProvider.notifier)
                          .clone(f);
                      if (created != null && context.mounted) {
                        context.go('/frameworks/${created.id}');
                      }
                    },
            ),
            if (f.draft)
              AdminButton(
                'Xóa bản nháp',
                secondary: true,
                onPressed: action.busy
                    ? null
                    : () async {
                        if (!await confirmAction(
                          context,
                          'Xóa bản nháp?',
                          'Thao tác này xóa bản nháp cùng các kỹ năng đã gắn.',
                        )) {
                          return;
                        }
                        if (await ref
                                .read(contentCommandsProvider.notifier)
                                .delete(f) &&
                            context.mounted) {
                          context.go('/frameworks');
                        }
                      },
              ),
            if (f.status == 'PUBLISHED')
              AdminButton(
                'Ngừng sử dụng',
                secondary: true,
                onPressed: action.busy
                    ? null
                    : () async {
                        if (!await confirmAction(
                          context,
                          'Ngừng sử dụng khung?',
                          'Người dùng mới sẽ không chọn được khung này. Mục tiêu và lịch sử cũ vẫn được giữ.',
                        )) {
                          return;
                        }
                        await ref
                            .read(contentCommandsProvider.notifier)
                            .retire(f);
                      },
              ),
          ],
        ),
        if (f.draft) ...[
          const SizedBox(height: 28),
          Paper(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Kiểm tra và công bố',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Kiểm tra cấu trúc khung đã lưu. Điều này chưa xác nhận ngân hàng câu hỏi hoặc điều kiện mở đánh giá.',
                ),
                if (dirty) ...[
                  const SizedBox(height: 12),
                  const Text('Hãy lưu kỹ năng trước khi kiểm tra và công bố.'),
                ],
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerLeft,
                  child: AdminButton(
                    'Kiểm tra khung',
                    secondary: true,
                    onPressed: action.busy || dirty
                        ? null
                        : () {
                            ref.invalidate(publicationProvider(f.id));
                            setState(() => requestedCheck = true);
                          },
                  ),
                ),
                if (report != null) ...[
                  const SizedBox(height: 16),
                  ...report.when(
                    loading: () => [const Text('Đang kiểm tra…')],
                    error: (e, _) => [FeedbackPanel(errorMessage(e))],
                    data: (r) => [
                      Text(
                        r.ready
                            ? 'Khung đáp ứng điều kiện công bố.'
                            : 'Khung chưa đủ điều kiện công bố.',
                      ),
                      for (final issue in r.issues)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text('• $issue'),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                if (canPublish) ...[
                  LabeledField(
                    'Ghi chú chuyên gia duyệt',
                    controller: note,
                    enabled: !action.busy,
                    maxLines: 3,
                    maxLength: 2000,
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AdminButton(
                      'Công bố khung',
                      busy: action.busy,
                      onPressed:
                          dirty ||
                              report?.asData?.value.ready != true ||
                              report?.asData?.value.revision != f.revision
                          ? null
                          : () async {
                              if (note.text.trim().isEmpty) {
                                setState(
                                  () => validation =
                                      'Nhập ghi chú duyệt trước khi công bố.',
                                );
                                return;
                              }
                              if (!await confirmAction(
                                context,
                                'Công bố khung?',
                                'Nội dung sẽ hiển thị để người học chọn mục tiêu và không thể sửa trực tiếp.',
                              )) {
                                return;
                              }
                              await ref
                                  .read(contentCommandsProvider.notifier)
                                  .publish(f, note.text.trim());
                            },
                    ),
                  ),
                ] else
                  const Text('Cần quyền chuyên gia để duyệt và công bố khung.'),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
