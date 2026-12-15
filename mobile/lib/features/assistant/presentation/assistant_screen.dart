import 'package:cupertino_ui/cupertino_ui.dart';

import '../../learning/presentation/learning_screen.dart';

class AssistantScreen extends StatelessWidget {
  const AssistantScreen({super.key});
  @override
  Widget build(BuildContext context) => const LearningScreen(agent: true);
}
