import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../career_providers.dart';
import 'onboarding_controller.dart';
import 'widgets/onboarding_choice.dart';
import 'widgets/onboarding_catalog_empty.dart';
import 'widgets/onboarding_layout.dart';

class CareerOnboardingScreen extends ConsumerWidget {
  const CareerOnboardingScreen({super.key});

  static (String, IconData) _appearance(String code) => switch (code) {
    'frontend_developer' => (
      'Giao diện web',
      CupertinoIcons.chevron_left_slash_chevron_right,
    ),
    'backend_developer' => (
      'API và dữ liệu',
      CupertinoIcons.square_stack_3d_up,
    ),
    'fullstack_developer' => (
      'Giao diện và hệ thống',
      CupertinoIcons.square_stack,
    ),
    'mobile_developer' => (
      'Ứng dụng di động',
      CupertinoIcons.device_phone_portrait,
    ),
    'qa_tester' => ('Kiểm thử phần mềm', CupertinoIcons.checkmark_shield),
    _ => ('Định hướng phỏng vấn IT', CupertinoIcons.briefcase),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(onboardingProvider);
    final controller = ref.read(onboardingProvider.notifier);
    final roles = ref.watch(careerRolesProvider);
    final roleAvailable =
        roles.asData?.value.any((r) => r.id == state.role?.id) ?? false;
    final remote = state.step == 2 ? ref.watch(publishedCatalogProvider) : null;
    final technologies =
        remote?.asData?.value.technologiesForRoleId(
          state.role!.id,
          state.level!,
        ) ??
        const <String>[];
    final canContinue = switch (state.step) {
      0 => roleAvailable,
      1 => roleAvailable && state.level != null,
      _ => roleAvailable && technologies.contains(state.technology),
    };
    return OnboardingLayout(
      step: state.step,
      title: switch (state.step) {
        0 => 'Bạn muốn hướng đến\nvị trí nào?',
        1 => 'Bạn đang ở\nchặng đường nào?',
        _ => 'Bạn muốn tập trung\nvào công nghệ nào?',
      },
      subtitle: switch (state.step) {
        0 => 'Chọn vị trí bạn muốn chinh phục.',
        1 => 'Chọn cấp độ mục tiêu phù hợp với hành trình của bạn.',
        _ => '${state.role!.name} · ${state.level}',
      },
      onPrevious: controller.back,
      onContinue: () async {
        if (state.step < 2) {
          controller.next();
        } else if (await controller.save() && context.mounted) {
          context.go('/home');
        }
      },
      canContinue: canContinue,
      saving: state.saving,
      children: [
        if (state.step == 0)
          if (roles.isLoading)
            const Padding(
              key: ValueKey('career-roles-loading'),
              padding: EdgeInsets.all(24),
              child: Center(child: CupertinoActivityIndicator()),
            )
          else if (roles.hasError)
            OnboardingCatalogEmpty.loadFailure(
              message: 'Chưa tải được danh sách vị trí. Bạn thử lại nhé.',
              onRetry: () => ref.invalidate(careerRolesProvider),
            )
          else if (roles.requireValue.isEmpty)
            _CatalogNotice(
              message: 'Chưa có vị trí đang hoạt động.',
              onRetry: () => ref.invalidate(careerRolesProvider),
            )
          else
            for (final role in roles.requireValue)
              OnboardingChoice(
                key: ValueKey(role.id),
                title: role.name,
                subtitle: _appearance(role.code).$1,
                icon: _appearance(role.code).$2,
                selected: state.role?.id == role.id,
                enabled: !state.saving,
                onTap: () => controller.selectRole(role),
              ),
        if (state.step == 1) ...[
          OnboardingChoice(
            title: 'Intern',
            subtitle: 'Bắt đầu từ nền tảng, sẵn sàng cho kỳ thực tập.',
            icon: CupertinoIcons.leaf_arrow_circlepath,
            selected: state.level == 'Intern',
            onTap: () => controller.selectLevel('Intern'),
          ),
          OnboardingChoice(
            title: 'Fresher',
            subtitle: 'Củng cố kiến thức, tự tin ứng tuyển vị trí đầu tiên.',
            icon: CupertinoIcons.paperplane,
            selected: state.level == 'Fresher',
            onTap: () => controller.selectLevel('Fresher'),
          ),
        ],
        if (state.step == 2)
          if (remote!.isLoading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CupertinoActivityIndicator()),
            )
          else if (remote.hasError)
            OnboardingCatalogEmpty.loadFailure(
              message: 'Chưa tải được công nghệ phù hợp. Bạn thử lại nhé.',
              onRetry: () => ref.invalidate(publishedCatalogProvider),
            )
          else if (technologies.isEmpty)
            OnboardingCatalogEmpty(
              onRetry: () => ref.invalidate(publishedCatalogProvider),
            )
          else
            for (final technology in technologies)
              OnboardingChoice(
                title: technology,
                subtitle:
                    remote.asData!.value.frameworks.any(
                      (f) =>
                          f.careerRoleId == state.role!.id &&
                          f.level == state.level &&
                          f.technology == technology &&
                          f.exploratory,
                    )
                    ? 'Đánh giá thăm dò · chưa có kết quả năng lực chính thức'
                    : 'Khung năng lực ${state.level} đã công bố',
                icon: CupertinoIcons.chevron_left_slash_chevron_right,
                selected: state.technology == technology,
                enabled: !state.saving,
                onTap: () => controller.selectTechnology(technology),
              ),
        if (state.error != null)
          Semantics(
            liveRegion: true,
            child: _CatalogNotice(message: state.error!),
          ),
      ],
    );
  }
}

class _CatalogNotice extends StatelessWidget {
  const _CatalogNotice({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    margin: const EdgeInsets.only(bottom: 16),
    decoration: BoxDecoration(
      color: AppColors.resolve(context, AppColors.surface),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.resolve(context, AppColors.line)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          message,
          style: TextStyle(
            fontSize: 13,
            height: 1.7,
            color: AppColors.resolve(context, AppColors.muted),
          ),
        ),
        if (onRetry != null)
          CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: onRetry,
            child: const Text('Tải lại'),
          ),
      ],
    ),
  );
}
