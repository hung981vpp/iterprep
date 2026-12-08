import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../shared/widgets/feature_placeholder.dart';

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});
  @override
  Widget build(BuildContext context) => const FeaturePlaceholder(
    title: 'Chào mừng\nbạn trở lại.',
    eyebrow: 'Tài khoản',
    back: true,
    message: 'Đăng nhập và đăng ký sẽ được kết nối với Supabase Auth ở bước tiếp theo. Hiện bạn đang xem khung ứng dụng, chưa có phiên đăng nhập.',
    icon: CupertinoIcons.person_crop_circle,
  );
}
