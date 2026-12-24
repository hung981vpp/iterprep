import 'package:material_ui/material_ui.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../../shared/widgets/admin_empty_state.dart';
import '../domain/content_models.dart';

class TargetDraft {
  TargetDraft(this.id, this.name, {SkillTarget? initial})
    : weight = TextEditingController(text: initial?.weight.toString() ?? ''),
      theta = TextEditingController(text: initial?.theta?.toString() ?? ''),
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
    if (w == null ||
        !w.isFinite ||
        w <= 0 ||
        (theta.text.trim().isNotEmpty && (t == null || !t.isFinite))) {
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

  Widget _addSkill() => AdminDropdown(
    'Thêm kỹ năng vào khung',
    key: const ValueKey('framework-add-skill'),
    choices: {
      for (final s in skills)
        if (s.active && !targets.any((t) => t.id == s.id)) s.id: s.name,
    },
    leading: const Icon(LucideIcons.plus, size: 15),
    onChanged: (id) => onAdd(skills.firstWhere((s) => s.id == id)),
  );

  @override
  Widget build(BuildContext context) => Paper(
    title: const Text('Kỹ năng trong khung'),
    trailing: KiteBadge('${targets.length} kỹ năng'),
    child: targets.isEmpty
        ? Column(
            children: [
              AdminEmptyState(
                title: 'Chưa chọn kỹ năng',
                description: enabled
                    ? 'Bạn có thể lưu bản nháp trống; cần bổ sung kỹ năng trước khi công bố.'
                    : 'Khung này chưa có kỹ năng.',
              ),
              if (enabled) ...[
                _addSkill(),
                const SizedBox(height: AdminSpacing.lg),
              ],
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final target in targets)
                Padding(
                  key: ValueKey('framework-target-${target.id}'),
                  padding: const EdgeInsets.only(bottom: AdminSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              target.name,
                              style: AdminTypography.bodyStrong(context),
                            ),
                          ),
                          if (enabled)
                            KiteTooltip(
                              message: 'Bỏ ${target.name}',
                              child: ShadIconButton.ghost(
                                icon: const Icon(LucideIcons.x, size: 16),
                                onPressed: () => onRemove(target),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: AdminSpacing.md),
                      AdminFormGrid(
                        children: [
                          LabeledField(
                            'Trọng số · ${target.name}',
                            controller: target.weight,
                            enabled: enabled,
                            onChanged: (_) => onChanged(),
                            placeholder: 'Nhập số lớn hơn 0',
                          ),
                          LabeledField(
                            'Mức năng lực cần đạt · ${target.name}',
                            controller: target.theta,
                            enabled: enabled,
                            onChanged: (_) => onChanged(),
                            placeholder:
                                'Chưa xác định — để trống khi lưu nháp',
                            helper: 'Chỉ nhập khi có căn cứ trên thang năng lực. Thiếu mục tiêu sẽ chưa được công bố.',
                          ),
                        ],
                      ),
                      AdminSwitch(
                        label: 'Bắt buộc đánh giá kỹ năng này',
                        value: target.required,
                        onChanged: enabled
                            ? (v) {
                                target.required = v;
                                onChanged();
                              }
                            : null,
                      ),
                      Divider(
                        height: 24,
                        thickness: 1,
                        color: KiteColors.of(context).border,
                      ),
                    ],
                  ),
                ),
              if (enabled)
                Align(alignment: Alignment.centerLeft, child: _addSkill()),
            ],
          ),
  );
}
