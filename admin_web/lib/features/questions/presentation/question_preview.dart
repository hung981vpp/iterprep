import 'package:material_ui/material_ui.dart';
import 'package:kite_ui/kite_ui.dart';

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
    this.title = 'Xem trước nội dung',
  });
  final String stem, correct, explanation, title;
  final String? code;
  final List<QuestionChoice> choices;

  @override
  Widget build(BuildContext context) => Paper(
    title: Text(title),
    trailing: KiteBadge('${choices.length} phương án'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          stem,
          style: KiteText.of(context).p.copyWith(fontSize: 16, height: 1.65),
        ),
        if ((code ?? '').isNotEmpty) ...[
          const SizedBox(height: AdminSpacing.lg),
          Container(
            padding: const EdgeInsets.all(AdminSpacing.lg),
            decoration: BoxDecoration(
              color: KiteColors.of(context).muted.withValues(alpha: .5),
              borderRadius: BorderRadius.circular(AdminRadius.input),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Đoạn mã',
                  style: KiteText.of(context).muted.copyWith(fontSize: 12),
                ),
                const SizedBox(height: AdminSpacing.sm),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SelectableText(
                    code!,
                    style: AdminTypography.code(context),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: AdminSpacing.xl),
        for (final c in choices)
          Container(
            key: ValueKey('question-preview-option-${c.id}'),
            margin: const EdgeInsets.only(bottom: AdminSpacing.sm),
            padding: const EdgeInsets.all(AdminSpacing.lg),
            decoration: BoxDecoration(
              color: c.id == correct
                  ? AdminColors.resolve(context, AdminColors.successSurface)
                  : KiteColors.of(context).card,
              borderRadius: BorderRadius.circular(AdminRadius.input),
              border: Border.all(
                color: c.id == correct
                    ? AdminColors.resolve(context, AdminColors.successBorder)
                    : KiteColors.of(context).border,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.id == correct
                        ? AdminColors.resolve(
                            context,
                            AdminColors.successBorder,
                          ).withValues(alpha: .15)
                        : KiteColors.of(context).muted,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(c.id, style: KiteText.of(context).small),
                ),
                const SizedBox(width: AdminSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (c.id == correct) ...[
                        const KiteBadge('Đáp án đúng', tone: KiteTone.success),
                        const SizedBox(height: AdminSpacing.sm),
                      ],
                      Text(
                        c.text,
                        style: KiteText.of(context).p.copyWith(height: 1.6),
                      ),
                      if (c.explanation.isNotEmpty) ...[
                        const SizedBox(height: AdminSpacing.sm),
                        Text(
                          c.explanation,
                          style: KiteText.of(context).muted
                              .copyWith(fontSize: 13, height: 1.6),
                        ),
                      ],
                      if (c.tag.isNotEmpty) ...[
                        const SizedBox(height: AdminSpacing.sm),
                        Text(
                          'Nhãn hiểu sai dự thảo: ${c.tag}',
                          style: KiteText.of(context).muted
                              .copyWith(fontSize: 12, height: 1.6),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (explanation.isNotEmpty) ...[
          const SizedBox(height: AdminSpacing.md),
          Divider(height: 1, color: KiteColors.of(context).border),
          const SizedBox(height: AdminSpacing.lg),
          Text('Giải thích', style: KiteText.of(context).large),
          const SizedBox(height: AdminSpacing.sm),
          Text(
            explanation,
            style: KiteText.of(context).p.copyWith(height: 1.65),
          ),
        ],
      ],
    ),
  );
}
