import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../shared/widgets/feature_placeholder.dart';

class AssistantScreen extends StatelessWidget {
  const AssistantScreen({super.key});
  @override
  Widget build(BuildContext context) => const FeaturePlaceholder(
    title: 'Một người bạn\ncùng học.',
    eyebrow: 'Trợ lý AI',
    message: 'Trợ lý sẽ giúp giải thích kiến thức và đề xuất lộ trình có nguồn tham khảo. Dịch vụ AI chưa được kết nối.',
    icon: CupertinoIcons.sparkles,
  );
}
