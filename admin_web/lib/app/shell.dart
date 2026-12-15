import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/auth_providers.dart';
import '../features/auth/account_provider.dart';
import '../shared/widgets/admin_widgets.dart';

import '../core/theme/admin_theme.dart';
import 'sections.dart';

class AdminShell extends ConsumerWidget {
  const AdminShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) => CupertinoPageScaffold(
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 900) {
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'IterPrep',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      CupertinoButton(
                        onPressed: () => _showNavigation(context),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(CupertinoIcons.bars, size: 20),
                            SizedBox(width: 8),
                            Text('Menu'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const _SessionBar(),
                Expanded(child: child),
              ],
            );
          }
          return Row(
            children: [
              Container(
                width: 264,
                decoration: BoxDecoration(
                  color: CupertinoDynamicColor.resolve(
                    AdminColors.paper,
                    context,
                  ),
                  border: Border(
                    right: BorderSide(
                      color: CupertinoDynamicColor.resolve(
                        AdminColors.line,
                        context,
                      ),
                    ),
                  ),
                ),
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    const Text(
                      'IterPrep',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 26,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Quản trị nội dung',
                      style: TextStyle(fontSize: 12, color: AdminColors.muted),
                    ),
                    const SizedBox(height: 16),
                    const _SessionBar(),
                    for (final group in ['Content Expert', 'Admin']) ...[
                      const SizedBox(height: 28),
                      Text(
                        group.toUpperCase(),
                        style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 1,
                          color: CupertinoDynamicColor.resolve(
                            AdminColors.muted,
                            context,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final section in adminSections.where(
                        (s) => s.group == group,
                      ))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: CupertinoButton(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 14,
                            ),
                            color:
                                (location == section.path ||
                                    location.startsWith('${section.path}/'))
                                ? CupertinoDynamicColor.resolve(
                                    AdminColors.background,
                                    context,
                                  )
                                : null,
                            onPressed: () => context.go(section.path),
                            child: Text(
                              section.title,
                              style: TextStyle(
                                fontSize: 14,
                                color:
                                    (location == section.path ||
                                        location.startsWith('${section.path}/'))
                                    ? CupertinoDynamicColor.resolve(
                                        AdminColors.primary,
                                        context,
                                      )
                                    : CupertinoDynamicColor.resolve(
                                        AdminColors.ink,
                                        context,
                                      ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              Expanded(child: child),
            ],
          );
        },
      ),
    ),
  );

  void _showNavigation(BuildContext context) => showCupertinoModalPopup<void>(
    context: context,
    builder: (popupContext) => CupertinoActionSheet(
      title: const Text('Điều hướng khung quản trị'),
      actions: adminSections
          .map(
            (section) => CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(popupContext);
                context.go(section.path);
              },
              child: Text('${section.title} · ${section.group}'),
            ),
          )
          .toList(),
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.pop(popupContext),
        child: const Text('Đóng'),
      ),
    ),
  );
}

class _SessionBar extends ConsumerWidget {
  const _SessionBar();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(adminAccountProvider).asData?.value;
    final action = ref.watch(authActionProvider);
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            account?.name ?? 'Tài khoản',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            account?.canPublish == true
                ? 'Chuyên gia nội dung'
                : 'Quản trị viên',
            style: TextStyle(
              color: CupertinoDynamicColor.resolve(AdminColors.muted, context),
              fontSize: 12,
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              CupertinoButton(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                onPressed: () => ref.invalidate(adminAccountProvider),
                child: const Text(
                  'Kiểm tra quyền',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                onPressed: action.busy
                    ? null
                    : () async {
                        if (await confirmAction(
                          context,
                          'Đăng xuất?',
                          'Biểu mẫu chưa lưu sẽ được đóng.',
                        )) {
                          ref.read(authActionProvider.notifier).signOut();
                        }
                      },
                child: const Text('Đăng xuất', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (action.message case final message?) Text(message),
        ],
      ),
    );
  }
}
