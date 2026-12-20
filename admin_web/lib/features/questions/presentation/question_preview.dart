import 'package:material_ui/material_ui.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../domain/question_models.dart';

class QuestionPreview extends StatelessWidget {
  const QuestionPreview({
    super.key,
    required this.stem,
    required this.choices,
    required this.correct,
    required this.explanation,
    this.code,
  });
  final String stem, correct, explanation;
  final String? code;
  final List<QuestionChoice> choices;

  @override
  Widget build(BuildContext context) => Paper(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AdminSectionHeader(
          kicker: 'BẢN XEM TRƯỚC',
          title: 'Xem trước nội dung',
        ),
        Text(stem, style: AdminTypography.body(context).copyWith(fontSize: 15)),
        if ((code ?? '').isNotEmpty) ...[
          const SizedBox(height: AdminSpacing.md),
          AdminCodeBlock(code!, label: 'ĐOẠN MÃ'),
        ],
        const SizedBox(height: AdminSpacing.lg),
        for (final c in choices)
          Container(
            margin: const EdgeInsets.only(bottom: AdminSpacing.sm),
            padding: const EdgeInsets.all(AdminSpacing.md),
            decoration: BoxDecoration(
              color: AdminColors.resolve(
                context,
                c.id == correct
                    ? AdminColors.successSurface
                    : AdminColors.inputSurface,
              ),
              borderRadius: BorderRadius.circular(AdminRadius.input),
              border: Border.all(
                color: AdminColors.resolve(
                  context,
                  c.id == correct
                      ? AdminColors.successBorder
                      : AdminColors.line,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${c.id}. ${c.text}${c.id == correct ? ' — Đáp án đúng' : ''}',
                  style: AdminTypography.body(context).copyWith(
                    fontWeight: c.id == correct
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
                if (c.explanation.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(c.explanation, style: AdminTypography.caption(context)),
                ],
                if (c.tag.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Nhãn hiểu sai dự thảo: ${c.tag}',
                    style: AdminTypography.caption(context).copyWith(
                      color: AdminColors.resolve(context, AdminColors.warning),
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (explanation.isNotEmpty) ...[
          const SizedBox(height: AdminSpacing.md),
          Container(
            padding: const EdgeInsets.all(AdminSpacing.md),
            decoration: BoxDecoration(
              color: AdminColors.resolve(context, AdminColors.tint),
              borderRadius: BorderRadius.circular(AdminRadius.input),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Giải thích', style: AdminTypography.bodyStrong(context)),
                const SizedBox(height: AdminSpacing.xs),
                Text(explanation, style: AdminTypography.body(context)),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}
