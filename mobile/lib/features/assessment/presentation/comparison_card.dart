import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../domain/reassessment.dart';

/// Before/after view built only from server values. No percentage, trend or
/// significance label is derived on the device.
class ComparisonCard extends StatelessWidget {
  const ComparisonCard({
    super.key,
    required this.comparison,
    required this.names,
  });
  final AssessmentComparison comparison;
  final Map<String, String> names;
  String _n(double value) => value.toStringAsFixed(2);
  String _status(String value) =>
      value == 'MET' ? 'Đạt mục tiêu' : 'Chưa đạt mục tiêu';
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionTitle('So sánh hai lần đánh giá'),
      const Notice(
        'Các ước lượng có độ bất định. Chênh lệch dương không tự chứng minh tiến bộ có ý nghĩa thống kê hoặc hiệu quả của lộ trình học.',
      ),
      const SizedBox(height: AppSpacing.md),
      for (final s in comparison.skills) ...[
        PaperCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                names[s.skillId] ?? 'Kỹ năng đã đánh giá',
                style: AppTypography.cardTitle(context),
              ),
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: StatusBadge(
                  'Trước: ${_status(s.statusBefore)} · Sau: ${_status(s.statusAfter)}',
                  tone: s.statusAfter == 'MET'
                      ? StatusTone.success
                      : StatusTone.warning,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              LayoutBuilder(
                builder: (context, constraints) {
                  final stacked =
                      constraints.maxWidth < 340 ||
                      MediaQuery.textScalerOf(context).scale(14) > 20;
                  final before = _Side(
                    kicker: 'Lần gốc',
                    value: _n(s.before),
                    detail:
                        'Trước: ${_n(s.before)} · SD ${_n(s.sdBefore)} · ${s.evidenceBefore} bằng chứng',
                  );
                  final after = _Side(
                    kicker: 'Đánh giá lại',
                    value: _n(s.after),
                    detail:
                        'Sau: ${_n(s.after)} · SD ${_n(s.sdAfter)} · ${s.evidenceAfter} bằng chứng',
                    emphasis: true,
                  );
                  return stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            before,
                            const SizedBox(height: AppSpacing.sm),
                            after,
                          ],
                        )
                      : IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: before),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(child: after),
                            ],
                          ),
                        );
                },
              ),
              const SizedBox(height: AppSpacing.md),
              InsetPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Chênh lệch ước lượng: ${_n(s.delta)} logit',
                      style: AppTypography.tabular(
                        AppTypography.bodyStrong(context),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Mục tiêu: ${_n(s.target)} · Khoảng thiếu hụt còn lại: ${_n(s.gap)}',
                      style: AppTypography.tabular(
                        AppTypography.caption(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
      ],
      const MutedText(
        'SD thể hiện độ bất định của ước lượng; không phải điểm trừ. Đây là kết quả đánh giá, khác với feedback luyện tập. Không có phần trăm cải thiện được suy ra từ logit.',
      ),
    ],
  );
}

class _Side extends StatelessWidget {
  const _Side({
    required this.kicker,
    required this.value,
    required this.detail,
    this.emphasis = false,
  });
  final String kicker, value, detail;
  final bool emphasis;
  @override
  Widget build(BuildContext context) => InsetPanel(
    color: emphasis ? AppColors.tint : AppColors.paper,
    borderColor: emphasis ? AppColors.borderStrong : AppColors.line,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Kicker(kicker),
        const SizedBox(height: AppSpacing.xs),
        Text(
          value,
          style: AppTypography.tabular(heading(24, context: context)),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          detail,
          style: AppTypography.tabular(AppTypography.caption(context)),
        ),
      ],
    ),
  );
}
