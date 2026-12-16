import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../auth/auth.dart';
import 'appearance_controller.dart';
import '../profile_providers.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authSessionProvider);
    final account = session.asData?.value.account;
    final action = ref.watch(authActionProvider);
    final profile = ref.watch(accountProfileProvider).asData?.value;
    return AppPage(
      title: 'Không gian\ncủa riêng bạn.',
      eyebrow: 'Cá nhân',
      children: [
        LinkRow(
          icon: CupertinoIcons.person_crop_circle,
          title: 'Tài khoản',
          subtitle: profile?.displayName ?? account?.label ?? 'Chưa đăng nhập',
          onTap: () =>
              context.push(account == null ? '/login' : '/profile/account'),
        ),
        if (account != null) ...[
          const SizedBox(height: 12),
          if (account.email != null) MutedText(account.email!),
          const SizedBox(height: 12),
          ActionButton(
            'Đăng xuất',
            secondary: true,
            busy: action.busy,
            onPressed: () => ref.read(authActionProvider.notifier).signOut(),
          ),
        ],
        if (action.message != null) ...[
          const SizedBox(height: 12),
          Notice(action.message!),
        ],
        const SizedBox(height: 12),
        LinkRow(
          icon: CupertinoIcons.flag,
          title: 'Mục tiêu đã lưu',
          subtitle: 'Mục tiêu hiện tại và trước đây',
          onTap: () => context.push('/goal/history'),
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
          padding: AppSpacing.lg,
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.resolve(context, AppColors.tint),
                  borderRadius: BorderRadius.circular(AppRadius.input),
                ),
                child: Icon(
                  CupertinoIcons.moon_stars,
                  size: 20,
                  color: AppColors.resolve(context, AppColors.primary),
                ),
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Text(
                  'Chế độ tối',
                  style: AppTypography.bodyStrong(context),
                ),
              ),
              Semantics(
                label: 'Chế độ tối',
                child: CupertinoSwitch(
                  value: ref.watch(brightnessProvider) == Brightness.dark,
                  onChanged: (value) async {
                    try {
                      await ref
                          .read(brightnessProvider.notifier)
                          .setDark(value);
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
          'IterPrep · Khung phát triển 0.1.0\nWarm Editorial · Flutter Cupertino',
        ),
      ],
    );
  }
}
