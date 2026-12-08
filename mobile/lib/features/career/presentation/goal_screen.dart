import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../career_providers.dart';
import 'goal_form_controller.dart';
import 'widgets/goal_choice_field.dart';

class GoalScreen extends ConsumerWidget {
  const GoalScreen({super.key});

  Future<void> _choose(
    BuildContext context,
    String label,
    List<String> options,
    ValueChanged<String> onSelect,
  ) async {
    final value = await showCupertinoModalPopup<String>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(label),
        actions: options
            .map(
              (option) => CupertinoActionSheetAction(
                onPressed: () => Navigator.pop(context, option),
                child: Text(option),
              ),
            )
            .toList(),
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
      ),
    );
    if (value != null && context.mounted) onSelect(value);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final form = ref.watch(goalFormProvider);
    final draft = form.goal;
    final catalog = ref.watch(careerCatalogProvider);
    final controller = ref.read(goalFormProvider.notifier);
    return AppPage(
      title: 'Bắt đầu từ\nđiểm đến.',
      eyebrow: 'Mục tiêu nghề nghiệp',
      back: true,
      subtitle: 'Chọn hướng đi phù hợp với chặng đường hiện tại của bạn.',
      children: [
        PaperCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GoalChoiceField(
                label: 'Vị trí nghề nghiệp',
                value: draft.role,
                onTap: form.saving
                    ? null
                    : () => _choose(
                        context,
                        'Vị trí nghề nghiệp',
                        catalog.roles,
                        controller.selectRole,
                      ),
              ),
              const SizedBox(height: 20),
              GoalChoiceField(
                label: 'Cấp độ',
                value: draft.level,
                onTap: form.saving
                    ? null
                    : () => _choose(
                        context,
                        'Cấp độ',
                        catalog.levels,
                        controller.selectLevel,
                      ),
              ),
              const SizedBox(height: 20),
              GoalChoiceField(
                label: 'Công nghệ',
                value: draft.technology,
                onTap: form.saving
                    ? null
                    : () => _choose(
                        context,
                        'Công nghệ',
                        catalog.technologiesFor(draft.role),
                        controller.selectTechnology,
                      ),
              ),
            ],
          ),
        ),
        const SectionTitle('Những kỹ năng sẽ khám phá'),
        PaperCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Kicker('Khung tham khảo · dữ liệu mẫu'),
              const SizedBox(height: 12),
              ...catalog
                  .skillsFor(draft.role)
                  .map(
                    (skill) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          const Icon(CupertinoIcons.circle, size: 12),
                          const SizedBox(width: 12),
                          Expanded(child: Text(skill)),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const Notice(
          'Danh mục này giúp bạn thử luồng chọn mục tiêu. Khung năng lực và điều kiện đánh giá cần được chuyên gia công bố trước khi sử dụng thật.',
        ),
        if (form.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              form.error!,
              style: TextStyle(
                color: AppColors.resolve(context, AppColors.error),
              ),
            ),
          ),
        const SizedBox(height: 24),
        ActionButton(
          'Lưu mục tiêu',
          busy: form.saving,
          onPressed: () async {
            final saved = await controller.save();
            if (saved && context.mounted) {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/home');
              }
            }
          },
        ),
      ],
    );
  }
}
