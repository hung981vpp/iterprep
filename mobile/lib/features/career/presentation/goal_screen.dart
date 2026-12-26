import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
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
    final remote = ref.watch(publishedCatalogProvider);
    final controller = ref.read(goalFormProvider.notifier);
    if (draft == null || remote.isLoading || remote.hasError) {
      return AppPage(
        title: 'Mục tiêu nghề nghiệp',
        compact: true,
        back: true,
        children: [
          if (remote.isLoading)
            const Text('Đang tải khung năng lực…')
          else if (remote.hasError) ...[
            Notice(
              remote.error is ApiFailure
                  ? (remote.error as ApiFailure).message
                  : 'Chưa tải được danh mục.',
            ),
            const SizedBox(height: 16),
            ActionButton(
              'Thử lại',
              onPressed: () => ref.invalidate(publishedCatalogProvider),
            ),
          ] else
            const Notice(
              'Chưa có khung năng lực được công bố. Bạn có thể chọn mục tiêu khi danh mục sẵn sàng.',
            ),
          const SizedBox(height: 20),
          ActionButton(
            'Mục tiêu đã lưu',
            secondary: true,
            onPressed: () => context.push('/goal/history'),
          ),
        ],
      );
    }
    return AppPage(
      title: 'Mục tiêu nghề nghiệp',
      compact: true,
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
                        catalog.levelsFor(draft.role),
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
                        catalog.technologiesAt(draft.role, draft.level),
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
              Kicker(
                catalog.frameworks.any(
                      (f) => f.id == draft.frameworkId && f.exploratory,
                    )
                    ? 'Phạm vi thăm dò · chưa công bố năng lực'
                    : 'Khung đã công bố · phiên bản ${draft.version ?? 1}',
              ),
              const SizedBox(height: 12),
              ...catalog
                  .goalSkills(draft)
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
          'Mục tiêu được lưu theo tài khoản. Mỗi thời điểm có một mục tiêu hiện tại; các mục tiêu trước vẫn nằm trong lịch sử.',
        ),
        if (form.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Notice(form.error!, tone: NoticeTone.error),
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
        const SizedBox(height: 16),
        ActionButton(
          'Mục tiêu đã lưu',
          secondary: true,
          onPressed: () => context.push('/goal/history'),
        ),
      ],
    );
  }
}
