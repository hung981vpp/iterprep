import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../shared/widgets/admin_widgets.dart';
import '../domain/content_models.dart';

class TargetDraft {
  TargetDraft(this.id, this.name, {SkillTarget? initial})
    : weight = TextEditingController(text: initial?.weight.toString() ?? ''),
      theta = TextEditingController(text: initial?.theta.toString() ?? ''),
      required = initial?.required ?? true;
  final String id, name;
  final TextEditingController weight, theta;
  bool required;
  void dispose() {
    weight.dispose();
    theta.dispose();
  }

  SkillTarget? parse() {
    final w = double.tryParse(weight.text.trim()),
        t = double.tryParse(theta.text.trim());
    if (w == null || t == null || !w.isFinite || !t.isFinite || w <= 0) {
      return null;
    }
    return SkillTarget(
      skillId: id,
      name: name,
      weight: w,
      theta: t,
      required: required,
    );
  }
}

class TargetFields extends StatelessWidget {
  const TargetFields({
    super.key,
    required this.targets,
    required this.skills,
    required this.enabled,
    required this.onChanged,
    required this.onAdd,
    required this.onRemove,
  });
  final List<TargetDraft> targets;
  final List<CatalogItem> skills;
  final bool enabled;
  final VoidCallback onChanged;
  final void Function(CatalogItem) onAdd;
  final void Function(TargetDraft) onRemove;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Kỹ năng trong khung',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 12),
      if (targets.isEmpty)
        const FeedbackPanel(
          'Chưa có kỹ năng. Bạn có thể lưu bản nháp trống; cần bổ sung trước khi công bố.',
        ),
      for (final target in targets)
        Paper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                target.name,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 12),
              LabeledField(
                'Trọng số · ${target.name}',
                controller: target.weight,
                enabled: enabled,
                onChanged: (_) => onChanged(),
                placeholder: 'Nhập số lớn hơn 0',
              ),
              LabeledField(
                'Mức mục tiêu (theta) · ${target.name}',
                controller: target.theta,
                enabled: enabled,
                onChanged: (_) => onChanged(),
                placeholder: 'Nhập giá trị do chuyên gia xác định',
              ),
              Row(
                children: [
                  const Expanded(child: Text('Kỹ năng bắt buộc')),
                  CupertinoSwitch(
                    value: target.required,
                    onChanged: enabled
                        ? (v) {
                            target.required = v;
                            onChanged();
                          }
                        : null,
                  ),
                ],
              ),
              if (enabled) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: AdminButton(
                    'Bỏ ${target.name}',
                    secondary: true,
                    onPressed: () => onRemove(target),
                  ),
                ),
              ],
            ],
          ),
        ),
      if (enabled)
        Align(
          alignment: Alignment.centerLeft,
          child: AdminButton(
            'Thêm kỹ năng vào khung',
            secondary: true,
            onPressed: () async {
              final available = skills
                  .where((s) => s.active && !targets.any((t) => t.id == s.id))
                  .toList();
              if (available.isEmpty) {
                await showCupertinoDialog<void>(
                  context: context,
                  builder: (context) => CupertinoAlertDialog(
                    title: const Text('Chưa có kỹ năng để thêm'),
                    content: const Text(
                      'Tạo hoặc kích hoạt kỹ năng trong danh mục trước.',
                    ),
                    actions: [
                      CupertinoDialogAction(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Đóng'),
                      ),
                    ],
                  ),
                );
                return;
              }
              final id = await chooseValue(context, 'Chọn kỹ năng', {
                for (final s in available) s.id: s.name,
              });
              if (id != null && context.mounted) {
                onAdd(available.firstWhere((s) => s.id == id));
              }
            },
          ),
        ),
    ],
  );
}
