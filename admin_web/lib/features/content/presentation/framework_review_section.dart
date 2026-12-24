import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';

/// Editorial evidence only; numeric measurement targets remain in the skills form.
class FrameworkReviewSection extends StatelessWidget {
  const FrameworkReviewSection({super.key, required this.content});
  final Map<String, dynamic> content;

  @override
  Widget build(BuildContext context) {
    final criteria = (content['criteria'] as List? ?? []).cast<Map>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Paper(
          title: const Text('Phạm vi và căn cứ'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(content['summary'] as String? ?? ''),
              const SizedBox(height: AdminSpacing.sm),
              Text(content['weight_basis'] as String? ?? ''),
              const SizedBox(height: AdminSpacing.sm),
              Text(
                content['coverage_note'] as String? ?? '',
                style: AdminTypography.caption(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: AdminSpacing.lg),
        for (final criterion in criteria) ...[
          Paper(
            title: Text('${criterion['id']} · ${criterion['title']}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(criterion['skill_name'] as String? ?? ''),
                const SizedBox(height: AdminSpacing.md),
                Text(
                  'Mức đạt dự kiến',
                  style: AdminTypography.bodyStrong(context),
                ),
                Text(criterion['expected'] as String? ?? ''),
                const SizedBox(height: AdminSpacing.sm),
                Text(
                  'Cần cải thiện khi',
                  style: AdminTypography.bodyStrong(context),
                ),
                Text(criterion['not_yet'] as String? ?? ''),
                const SizedBox(height: AdminSpacing.sm),
                Text(criterion['coverage'] as String? ?? ''),
                Text(
                  criterion['gap'] as String? ?? '',
                  style: AdminTypography.caption(context),
                ),
                const SizedBox(height: AdminSpacing.sm),
                Wrap(
                  spacing: AdminSpacing.sm,
                  runSpacing: AdminSpacing.sm,
                  children: [
                    for (final q in criterion['questions'] as List? ?? [])
                      AdminButton(
                        q['code'] as String,
                        secondary: true,
                        onPressed: () => context.go('/questions/${q['id']}'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AdminSpacing.lg),
        ],
      ],
    );
  }
}
