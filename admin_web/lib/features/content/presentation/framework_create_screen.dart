import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';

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
    return AdminPage(
      eyebrow: 'CHUYÊN GIA NỘI DUNG · KHUNG NĂNG LỰC',
      title: 'Tạo bản nháp',
      subtitle: 'Phiên bản do hệ thống cấp. Trọng số và mức mục tiêu cần được chuyên gia xác định.',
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AdminSectionHeader(
                kicker: 'PHẠM VI KHUNG',
                title: 'Vị trí, cấp độ và công nghệ',
              ),
              Wrap(
                spacing: AdminSpacing.md,
                runSpacing: AdminSpacing.md,
                children: [
                  AdminButton(
                    'Vị trí: ${widget.roles.firstWhere((r) => r.id == role).name}',
                    secondary: true,
                    leading: const Icon(LucideIcons.briefcase, size: 15),
                    onPressed: action.busy
                        ? null
                        : () async {
                            final v = await chooseValue(context, 'Vị trí', {
                              for (final r in widget.roles) r.id: r.name,
                            });
                            if (v != null && mounted) setState(() => role = v);
                          },
                  ),
                  AdminButton(
                    'Cấp độ: ${levelLabels[level]}',
                    secondary: true,
                    leading: const Icon(LucideIcons.graduationCap, size: 15),
                    onPressed: action.busy
                        ? null
                        : () async {
                            final v = await chooseValue(
                              context,
                              'Cấp độ',
                              levelLabels,
                            );
                            if (v != null && mounted) setState(() => level = v);
                          },
                  ),
                  AdminButton(
                    'Công nghệ: ${widget.technologies.firstWhere((t) => t.id == technology).name}',
                    secondary: true,
                    leading: const Icon(LucideIcons.codeXml, size: 15),
                    onPressed: action.busy
                        ? null
                        : () async {
                            final v = await chooseValue(context, 'Công nghệ', {
                              for (final t in widget.technologies) t.id: t.name,
                            });
                            if (v != null && mounted) {
                              setState(() => technology = v);
                            }
                          },
                  ),
                ],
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
        const SizedBox(height: AdminSpacing.xl),
        if (validation ?? action.error case final error?)
          AdminToastNotice(error, tone: AdminNoticeTone.error),
        Wrap(
          spacing: AdminSpacing.md,
          runSpacing: AdminSpacing.md,
          children: [
            AdminButton(
              'Lưu bản nháp',
              busy: action.busy,
              leading: const Icon(LucideIcons.save, size: 15),
              onPressed: () async {
                final values = targets.map((t) => t.parse()).toList();
                if (values.any((t) => t == null)) {
                  setState(
                    () => validation = 'Nhập trọng số dương và mức mục tiêu hữu hạn cho từng kỹ năng.',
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
    );
  }
}
