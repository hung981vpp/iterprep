import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../shared/widgets/widgets.dart';
import '../domain/reassessment.dart';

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
      const SizedBox(height: 12),
      for (final s in comparison.skills) ...[
        PaperCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                names[s.skillId] ?? 'Kỹ năng đã đánh giá',
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Trước: ${_n(s.before)} · SD ${_n(s.sdBefore)} · ${s.evidenceBefore} bằng chứng',
              ),
              const SizedBox(height: 8),
              Text(
                'Sau: ${_n(s.after)} · SD ${_n(s.sdAfter)} · ${s.evidenceAfter} bằng chứng',
              ),
              const SizedBox(height: 8),
              Text('${_status(s.statusBefore)} → ${_status(s.statusAfter)}'),
              const SizedBox(height: 8),
              Text('Chênh lệch ước lượng: ${_n(s.delta)} logit'),
              Text(
                'Mục tiêu: ${_n(s.target)} · Khoảng thiếu hụt còn lại: ${_n(s.gap)}',
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      const MutedText(
        'SD thể hiện độ bất định của ước lượng; không phải điểm trừ. Đây là kết quả đánh giá, khác với feedback luyện tập. Không có phần trăm cải thiện được suy ra từ logit.',
      ),
    ],
  );
}
