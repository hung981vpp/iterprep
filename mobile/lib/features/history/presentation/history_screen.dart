import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../shared/widgets/feature_placeholder.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});
  @override
  Widget build(BuildContext context) => const FeaturePlaceholder(
    title: 'Mỗi bước đi\nđều có ý nghĩa.',
    eyebrow: 'Lịch sử học tập',
    back: true,
    message: 'Chưa có hoạt động. Lịch sử đánh giá và luyện tập sẽ được hiển thị riêng khi các dịch vụ được kết nối.',
    icon: CupertinoIcons.clock,
  );
}
