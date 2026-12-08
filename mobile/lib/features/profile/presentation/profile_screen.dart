import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/widgets.dart';
import 'appearance_controller.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => AppPage(
    title: 'Không gian\ncủa riêng bạn.',
    eyebrow: 'Cá nhân',
    children: [
      LinkRow(
        icon: CupertinoIcons.person_crop_circle,
        title: 'Tài khoản',
        subtitle: 'Chưa đăng nhập · bản khung',
        onTap: () => context.push('/login'),
      ),
      const SizedBox(height: 12),
      LinkRow(
        icon: CupertinoIcons.clock,
        title: 'Lịch sử học tập',
        subtitle: 'Đánh giá và luyện tập',
        onTap: () => context.push('/history'),
      ),
      const SectionTitle('Giao diện'),
      PaperCard(
        child: Row(
          children: [
            const Expanded(child: Text('Chế độ tối')),
            Semantics(
              label: 'Chế độ tối',
              child: CupertinoSwitch(
                value: ref.watch(brightnessProvider) == Brightness.dark,
                onChanged: (value) async {
                  try {
                    await ref.read(brightnessProvider.notifier).setDark(value);
                  } catch (_) {
                    if (context.mounted) {
                      await showMessage(
                        context,
                        'Chưa lưu được',
                        'Vui lòng thử đổi giao diện lại.',
                      );
                    }
                  }
                },
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 24),
      const MutedText(
        'Trắc Nghiệm 247 · Khung phát triển 0.1.0\nWarm Editorial · Flutter Cupertino',
      ),
    ],
  );
}
