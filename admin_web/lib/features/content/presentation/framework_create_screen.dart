import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../content_providers.dart';
import '../domain/content_models.dart';
import 'content_commands.dart';
import 'target_fields.dart';

class FrameworkCreateScreen extends ConsumerWidget {
  const FrameworkCreateScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roles = ref.watch(rolesProvider),
        tech = ref.watch(catalogProvider(CatalogKind.technology)),
        skills = ref.watch(catalogProvider(CatalogKind.skill));
    final error = roles.error ?? tech.error ?? skills.error;
    if (error != null) {
      return AdminPage(
        eyebrow: 'CHUYÊN GIA NỘI DUNG · KHUNG NĂNG LỰC',
        title: 'Tạo bản nháp',
        children: [
          FeedbackPanel(
            errorMessage(error),
            tone: AdminNoticeTone.error,
            onRetry: () {
              ref.invalidate(rolesProvider);
              ref.invalidate(catalogProvider(CatalogKind.technology));
              ref.invalidate(catalogProvider(CatalogKind.skill));
            },
          ),
        ],
      );
    }
    if (roles.isLoading || tech.isLoading || skills.isLoading) {
      return const AdminPage(
        eyebrow: 'CHUYÊN GIA NỘI DUNG · KHUNG NĂNG LỰC',
        title: 'Tạo bản nháp',
        children: [AdminSkeleton(label: 'Đang tải danh mục…')],
      );
    }
    final roleItems = roles.requireValue.where((r) => r.active).toList(),
        technologies = tech.requireValue.where((t) => t.active).toList();
    if (roleItems.isEmpty || technologies.isEmpty) {
      return AdminPage(
        eyebrow: 'CHUYÊN GIA NỘI DUNG · KHUNG NĂNG LỰC',
        title: 'Chuẩn bị danh mục',
        children: [
          const FeedbackPanel(
            'Cần có vị trí và công nghệ đang hoạt động để tạo khung.',
            tone: AdminNoticeTone.warning,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: AdminButton(
              'Quản lý công nghệ',
              onPressed: () => context.go('/technologies'),
            ),
          ),
        ],
      );
    }
    return _CreateForm(
      roles: roleItems,
      technologies: technologies,
      skills: skills.requireValue,
    );
  }
}

class _CreateForm extends ConsumerStatefulWidget {
  const _CreateForm({
    required this.roles,
    required this.technologies,
    required this.skills,
  });
  final List<CareerRole> roles;
  final List<CatalogItem> technologies, skills;
  @override
  ConsumerState<_CreateForm> createState() => _CreateFormState();
}

class _CreateFormState extends ConsumerState<_CreateForm> {
  late String role = widget.roles.first.id,
      technology = widget.technologies.first.id;
  String level = 'INTERN';
  String? validation;
  final targets = <TargetDraft>[];

  @override
  void dispose() {
    for (final t in targets) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final action = ref.watch(contentCommandsProvider);
    return AdminEditorPage(
      icon: LucideIcons.layers,
      summary: 'Khung năng lực xác định những kỹ năng cần có cho một mục tiêu nghề nghiệp.',
      notes: const [
        'Chọn đúng vị trí, cấp độ và công nghệ trước khi thêm kỹ năng.',
        'Có thể lưu nháp khi chưa có mức mục tiêu. Công bố là thao tác riêng.',
      ],
      title: 'Tạo khung năng lực',
      subtitle: 'Chọn phạm vi áp dụng và thêm các kỹ năng cần đánh giá.',
      actions: [
        AdminButton(
          'Về danh sách',
          secondary: true,
          leading: const Icon(LucideIcons.arrowLeft, size: 15),
          onPressed: action.busy ? null : () => context.go('/frameworks'),
        ),
      ],
      children: [
        Paper(
          title: const Text('Thông tin khung'),
          description: const Text(
            'Xác định vị trí nghề nghiệp, cấp độ và công nghệ.',
          ),
          child: AdminFormGrid(
            maxColumns: 3,
            minColumnWidth: 220,
            children: [
              KiteField(
                label: 'Vị trí nghề nghiệp',
                child: AdminDropdown(
                  widget.roles.firstWhere((r) => r.id == role).name,
                  key: const ValueKey('framework-role-select'),
                  expand: true,
                  value: role,
                  choices: {for (final r in widget.roles) r.id: r.name},
                  onChanged: action.busy
                      ? null
                      : (v) => setState(() => role = v),
                ),
              ),
              KiteField(
                label: 'Cấp độ',
                child: AdminDropdown(
                  levelLabels[level]!,
                  key: const ValueKey('framework-level-select'),
                  expand: true,
                  value: level,
                  choices: levelLabels,
                  onChanged: action.busy
                      ? null
                      : (v) => setState(() => level = v),
                ),
              ),
              KiteField(
                label: 'Công nghệ',
                child: AdminDropdown(
                  widget.technologies
                      .firstWhere((t) => t.id == technology)
                      .name,
                  key: const ValueKey('framework-technology-select'),
                  expand: true,
                  value: technology,
                  choices: {for (final t in widget.technologies) t.id: t.name},
                  onChanged: action.busy
                      ? null
                      : (v) => setState(() => technology = v),
                ),
              ),
            ],
          ),
        ),
        TargetFields(
          targets: targets,
          skills: widget.skills,
          enabled: !action.busy,
          onChanged: () => setState(() {}),
          onAdd: (s) => setState(() => targets.add(TargetDraft(s.id, s.name))),
          onRemove: (t) => setState(() {
            targets.remove(t);
            t.dispose();
          }),
        ),
        const SizedBox(height: AdminSpacing.sm),
        if (validation ?? action.error case final error?)
          AdminToastNotice(error, tone: AdminNoticeTone.error),
        Paper(
          padding: const EdgeInsets.all(AdminSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Phiên bản do hệ thống cấp. Trọng số và mức mục tiêu cần được chuyên gia xác định.',
                style: KiteText.of(context).muted.copyWith(fontSize: 12),
              ),
              const SizedBox(height: AdminSpacing.md),
              AdminEditorActions(
                children: [
                  AdminButton(
                    'Hủy',
                    secondary: true,
                    onPressed: action.busy
                        ? null
                        : () => context.go('/frameworks'),
                  ),
                  AdminButton(
                    'Lưu bản nháp',
                    busy: action.busy,
                    leading: const Icon(LucideIcons.save, size: 15),
                    onPressed: () async {
                      final values = targets.map((t) => t.parse()).toList();
                      if (values.any((t) => t == null)) {
                        setState(
                          () => validation = 'Nhập trọng số lớn hơn 0. Có thể để trống mức mục tiêu khi lưu nháp.',
                        );
                        return;
                      }
                      setState(() => validation = null);
                      final result = await ref
                          .read(contentCommandsProvider.notifier)
                          .create(
                            role,
                            level,
                            technology,
                            values.cast<SkillTarget>(),
                          );
                      if (result != null && context.mounted) {
                        context.go('/frameworks/${result.id}');
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
