import 'package:cupertino_ui/cupertino_ui.dart';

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
        const Text(
          'Xem trước nội dung',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 16),
        Text(stem),
        if ((code ?? '').isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            code!,
            style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 14),
          ),
        ],
        const SizedBox(height: 16),
        for (final c in choices) ...[
          Text(
            '${c.id}. ${c.text}${c.id == correct ? ' — Đáp án đúng' : ''}',
            style: TextStyle(
              fontWeight: c.id == correct ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          if (c.explanation.isNotEmpty) Text(c.explanation),
          if (c.tag.isNotEmpty) Text('Nhãn hiểu sai dự thảo: ${c.tag}'),
          const SizedBox(height: 12),
        ],
        if (explanation.isNotEmpty) ...[
          const Text(
            'Giải thích',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(explanation),
        ],
      ],
    ),
  );
}
