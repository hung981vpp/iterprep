import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../shared/widgets/feature_placeholder.dart';

class CompetencyScreen extends StatelessWidget {
  const CompetencyScreen({super.key});
  @override
  Widget build(BuildContext context) => const FeaturePlaceholder(
    title: 'Hiểu rõ\nnăng lực của bạn.',
    eyebrow: 'Hồ sơ năng lực',
    back: true,
    message: 'Chưa có phiên đánh giá hoàn tất. Khi có đủ bằng chứng, hồ sơ sẽ hiển thị ước lượng năng lực, độ bất định và trạng thái từng kỹ năng.',
    icon: CupertinoIcons.chart_bar_alt_fill,
  );
}
