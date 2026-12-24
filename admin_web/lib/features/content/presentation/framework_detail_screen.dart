import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../auth/account_provider.dart';
import '../content_providers.dart';
import '../domain/content_models.dart';
import 'content_commands.dart';
import 'target_fields.dart';
import 'framework_review_section.dart';

class FrameworkDetailScreen extends ConsumerWidget {
  const FrameworkDetailScreen({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(frameworkProvider(id))
      .when(
        skipLoadingOnRefresh: false,
        loading: () => const AdminPage(
          eyebrow: 'CHUYÊN GIA NỘI DUNG · KHUNG NĂNG LỰC',
          title: 'Khung năng lực',
          children: [AdminSkeleton(label: 'Đang tải khung…')],
        ),
        error: (e, _) => AdminPage(
          eyebrow: 'CHUYÊN GIA NỘI DUNG · KHUNG NĂNG LỰC',
          title: 'Khung năng lực',
          children: [
            FeedbackPanel(
              errorMessage(e),
              tone: AdminNoticeTone.error,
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
    return AdminEditorPage(
      icon: LucideIcons.layers,
      summary: f.draft
          ? 'Chỉnh nội dung bản nháp. Các phiên bản trước vẫn được giữ nguyên.'
          : 'Nội dung đã công bố được giữ nguyên. Tạo phiên bản mới nếu cần thay đổi.',
      notes: const [
        'Trọng số thể hiện mức quan trọng của kỹ năng trong khung.',
        'Mức mục tiêu cần có căn cứ trước khi công bố. Không tự điền để vượt điều kiện.',
      ],
      title: f.role,
      subtitle:
          '${levelLabels[f.level]} · ${f.technologyName} · Phiên bản ${f.version} · ${statusLabels[f.status]} · Lần sửa ${f.revision}',
      actions: [
        AdminButton(
          'Về danh sách',
          secondary: true,
          leading: const Icon(LucideIcons.arrowLeft, size: 15),
          onPressed: action.busy ? null : () => context.go('/frameworks'),
        ),
        AdminButton(
          'Tải lại khung',
          secondary: true,
          leading: const Icon(LucideIcons.refreshCw, size: 15),
          onPressed: action.busy
              ? null
              : () async {
                  if (await confirmAction(
                    context,
                    'Tải lại khung?',
                    'Nội dung chưa lưu trong biểu mẫu sẽ được bỏ.',
                    destructive: false,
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
                Wrap(
                  spacing: AdminSpacing.sm,
                  runSpacing: AdminSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AdminStatusBadge(
                      statusLabels[f.status] ?? f.status,
                      tone: f.status == 'PUBLISHED'
                          ? AdminStatusTone.success
                          : AdminStatusTone.neutral,
                    ),
                    Text(
                      'Phiên bản ${f.version} · Lần sửa ${f.revision}',
                      style: AdminTypography.caption(context),
                    ),
                  ],
                ),
                const SizedBox(height: AdminSpacing.md),
                Text(
                  'Nội dung đã công bố được giữ nguyên. Sao chép để tạo phiên bản mới.',
                  style: AdminTypography.body(context),
                ),
                if (f.approvalNote != null) ...[
                  const SizedBox(height: AdminSpacing.sm),
                  Text(
                    'Ghi chú duyệt: ${f.approvalNote}',
                    style: AdminTypography.caption(context),
                  ),
                ],
                if (f.publishedAt != null) ...[
                  const SizedBox(height: AdminSpacing.xs),
                  Text(
                    'Công bố: ${f.publishedAt}',
                    style: AdminTypography.caption(context),
                  ),
                ],
              ],
            ),
          ),
        if (catalog.hasError)
          FeedbackPanel(
            errorMessage(catalog.error!),
            tone: AdminNoticeTone.error,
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
        const SizedBox(height: AdminSpacing.lg),
        if (f.reviewContent.isNotEmpty)
          FrameworkReviewSection(content: f.reviewContent),
        if (validation ?? action.error case final error?)
          AdminToastNotice(error, tone: AdminNoticeTone.error),
        Paper(
          padding: const EdgeInsets.all(AdminSpacing.lg),
          child: Wrap(
            spacing: AdminSpacing.md,
            runSpacing: AdminSpacing.md,
            children: [
              if (f.draft)
                AdminButton(
                  'Lưu kỹ năng',
                  busy: action.busy,
                  leading: const Icon(LucideIcons.save, size: 15),
                  onPressed: () async {
                    final values = targets.map((t) => t.parse()).toList();
                    if (values.any((t) => t == null)) {
                      setState(
                        () => validation = 'Nhập trọng số lớn hơn 0. Mức mục tiêu có thể để trống khi lưu nháp; nếu nhập phải là số hợp lệ.',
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
                leading: const Icon(LucideIcons.copy, size: 15),
                onPressed: action.busy
                    ? null
                    : () async {
                        if (!await confirmAction(
                          context,
                          'Sao chép khung?',
                          'Tạo bản nháp mới từ nội dung đã lưu. Thay đổi chưa lưu sẽ không được sao chép.',
                          destructive: false,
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
                  leading: const Icon(LucideIcons.trash2, size: 15),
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
                  leading: const Icon(LucideIcons.archive, size: 15),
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
        ),
        if (f.draft) ...[
          const SizedBox(height: AdminSpacing.md),
          Paper(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AdminSectionHeader(
                  kicker: 'PHÊ DUYỆT & CÔNG BỐ',
                  title: 'Kiểm tra và công bố',
                  subtitle: 'Kiểm tra cấu trúc khung đã lưu. Điều này chưa xác nhận ngân hàng câu hỏi hoặc điều kiện mở đánh giá.',
                ),
                if (dirty)
                  const FeedbackPanel(
                    'Hãy lưu kỹ năng trước khi kiểm tra và công bố.',
                    tone: AdminNoticeTone.warning,
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: AdminButton(
                    'Kiểm tra khung',
                    secondary: true,
                    leading: const Icon(LucideIcons.shieldCheck, size: 15),
                    onPressed: action.busy || dirty
                        ? null
                        : () {
                            ref.invalidate(publicationProvider(f.id));
                            setState(() => requestedCheck = true);
                          },
                  ),
                ),
                if (report != null) ...[
                  const SizedBox(height: AdminSpacing.lg),
                  ...report.when(
                    loading: () => [
                      const AdminSkeleton.compact(label: 'Đang kiểm tra…'),
                    ],
                    error: (e, _) => [
                      FeedbackPanel(
                        errorMessage(e),
                        tone: AdminNoticeTone.error,
                      ),
                    ],
                    data: (r) => [
                      FeedbackPanel(
                        r.ready
                            ? 'Khung đáp ứng điều kiện công bố.'
                            : 'Khung chưa đủ điều kiện công bố.',
                        tone: r.ready
                            ? AdminNoticeTone.success
                            : AdminNoticeTone.warning,
                      ),
                      for (final issue in r.issues)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            '• $issue',
                            style: AdminTypography.body(context),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: AdminSpacing.lg),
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
                      leading: const Icon(LucideIcons.badgeCheck, size: 15),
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
                                destructive: false,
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
                  const FeedbackPanel(
                    'Cần quyền chuyên gia để duyệt và công bố khung.',
                    tone: AdminNoticeTone.info,
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
