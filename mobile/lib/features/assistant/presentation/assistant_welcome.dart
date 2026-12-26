import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_ai_elements/flutter_ai_elements.dart';

import '../../../core/theme/app_theme.dart';

class AssistantWelcome extends StatelessWidget {
  const AssistantWelcome({super.key, required this.onSuggestion});
  final ValueChanged<String> onSuggestion;

  static const _prompts = {
    'Giải thích kiến thức':
        'Giải thích giúp tôi sự khác nhau giữa POST và PUT, kèm ví dụ.',
    'Gợi ý ôn tập': 'Tôi nên ôn Python cho phỏng vấn Fresher như thế nào?',
    'Chọn mục tiêu': 'Hướng dẫn tôi chọn mục tiêu nghề nghiệp trong IterPrep.',
    'Giúp tôi làm bài':
        'Tôi có thể tạm dừng và tiếp tục bài đánh giá như thế nào?',
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: AppSpacing.xxl),
      AiEmptyState(
        title: 'Mình có thể giúp gì?',
        subtitle:
            'Cùng gỡ một câu khó, tìm cách ôn tập\nhay khám phá IterPrep.',
        glyph: ExcludeSemantics(
          child: Icon(
            CupertinoIcons.sparkles,
            size: 36,
            color: AppColors.resolve(context, AppColors.primary),
          ),
        ),
        titleStyle: AppTypography.section(context).copyWith(fontSize: 26),
        subtitleStyle: AppTypography.body(context).copyWith(
          fontSize: 14,
          color: AppColors.resolve(context, AppColors.muted),
        ),
      ),
      AiSuggestions(
        suggestions: _prompts.keys.toList(growable: false),
        layout: AiSuggestionsLayout.grid,
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        onSelected: (label) => onSuggestion(_prompts[label]!),
      ),
    ],
  );
}
