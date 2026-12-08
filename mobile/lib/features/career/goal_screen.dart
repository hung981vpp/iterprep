import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../shared/widgets.dart';
import 'career.dart';

class GoalScreen extends ConsumerStatefulWidget {
  const GoalScreen({super.key});
  @override
  ConsumerState<GoalScreen> createState() => _GoalScreenState();
}

class _GoalScreenState extends ConsumerState<GoalScreen> {
  late String role, level, technology;
  bool saving = false;
  String? error;
  @override
  void initState() {
    super.initState();
    final goal = ref.read(goalProvider);
    role = goal?.role ?? 'Backend Developer';
    level = goal?.level ?? 'Fresher';
    technology = goal?.technology ?? 'Python';
  }

  Future<void> choose(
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
    if (value != null && mounted) setState(() => onSelect(value));
  }

  @override
  Widget build(BuildContext context) {
    final draft = CareerGoal(role: role, level: level, technology: technology);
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
              _field(
                'Vị trí nghề nghiệp',
                role,
                () => choose(
                  'Vị trí nghề nghiệp',
                  careerTechnologies.keys.toList(),
                  (v) {
                    role = v;
                    technology = careerTechnologies[v]!.first;
                  },
                ),
              ),
              const SizedBox(height: 20),
              _field(
                'Cấp độ',
                level,
                () => choose('Cấp độ', ['Intern', 'Fresher'], (v) => level = v),
              ),
              const SizedBox(height: 20),
              _field(
                'Công nghệ',
                technology,
                () => choose(
                  'Công nghệ',
                  careerTechnologies[role]!,
                  (v) => technology = v,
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
              ...draft.skills.map(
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
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              error!,
              style: TextStyle(
                color: AppColors.resolve(context, AppColors.error),
              ),
            ),
          ),
        const SizedBox(height: 24),
        ActionButton(
          'Lưu mục tiêu',
          busy: saving,
          onPressed: () async {
            setState(() {
              saving = true;
              error = null;
            });
            try {
              await ref.read(goalProvider.notifier).save(draft);
              if (context.mounted) {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/home');
                }
              }
            } catch (_) {
              if (mounted) {
                setState(() {
                  saving = false;
                  error = 'Chưa lưu được mục tiêu. Vui lòng thử lại.';
                });
              }
            }
          },
        ),
      ],
    );
  }

  Widget _field(String label, String value, VoidCallback onTap) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 8),
      CupertinoButton(
        padding: const EdgeInsets.all(14),
        color: AppColors.resolve(context, AppColors.background),
        onPressed: saving ? null : onTap,
        child: Row(
          children: [
            Expanded(
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 15,
                  color: AppColors.resolve(context, AppColors.ink),
                ),
              ),
            ),
            const Icon(CupertinoIcons.chevron_down, size: 16),
          ],
        ),
      ),
    ],
  );
}
