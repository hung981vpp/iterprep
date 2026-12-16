import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/auth_providers.dart';
import '../features/auth/account_provider.dart';
import '../shared/navigation/admin_section.dart';
import '../shared/widgets/admin_widgets.dart';
import '../shared/widgets/admin_theme_selector.dart';

import '../core/theme/admin_theme.dart';
import 'sections.dart';

const _sectionIcons = {
  '/overview': CupertinoIcons.square_grid_2x2,
  '/frameworks': CupertinoIcons.layers_alt,
  '/skills': CupertinoIcons.sparkles,
  '/technologies': CupertinoIcons.chevron_left_slash_chevron_right,
  '/questions': CupertinoIcons.doc_text,
  '/reviews': CupertinoIcons.checkmark_seal,
  '/sources': CupertinoIcons.book,
  '/reports': CupertinoIcons.flag,
  '/accounts': CupertinoIcons.person_2,
  '/settings': CupertinoIcons.slider_horizontal_3,
  '/audit': CupertinoIcons.shield,
};

const _groupLabels = {
  'Content Expert': 'CHUYÊN GIA NỘI DUNG',
  'Admin': 'QUẢN TRỊ HỆ THỐNG',
};

/// Brand masthead shared by the sidebar and the compact header.
class AdminMasthead extends StatelessWidget {
  const AdminMasthead({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: AdminColors.resolve(context, AdminColors.brandNavy),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: AdminColors.resolve(context, AdminColors.brandNavyBorder),
          ),
        ),
        child: const Icon(
          CupertinoIcons.circle_lefthalf_fill,
          size: 15,
          color: AdminColors.brandCream,
        ),
      ),
      const SizedBox(width: AdminSpacing.md),
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'IterPrep',
              style: AdminTypography.display(context)
                  .copyWith(fontSize: compact ? 16 : 22, height: 1.2),
            ),
            if (!compact)
              Text(
                'Quản trị nội dung & AI',
                style: AdminTypography.caption(context),
              ),
          ],
        ),
      ),
    ],
  );
}

class AdminShell extends ConsumerWidget {
  const AdminShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;
  bool _active(AdminSection section) =>
      location == section.path || location.startsWith('${section.path}/');
  @override
  Widget build(BuildContext context, WidgetRef ref) => CupertinoPageScaffold(
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 900) {
            return Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AdminSpacing.lg,
                    vertical: AdminSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: AdminColors.resolve(context, AdminColors.paper),
                    border: Border(
                      bottom: BorderSide(
                        color: AdminColors.resolve(context, AdminColors.line),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: AdminMasthead(compact: true),
                        ),
                      ),
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        onPressed: () => _showNavigation(context),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(CupertinoIcons.bars, size: 20),
                            const SizedBox(width: 8),
                            Text(
                              'Menu',
                              style: AdminTypography.bodyStrong(context),
                            ),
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
                width: 272,
                decoration: BoxDecoration(
                  color: AdminColors.resolve(context, AdminColors.sidebar),
                  border: Border(
                    right: BorderSide(
                      color: AdminColors.resolve(context, AdminColors.line),
                    ),
                  ),
                ),
                child: ListView(
                  padding: const EdgeInsets.all(AdminSpacing.xl),
                  children: [
                    const AdminMasthead(),
                    const SizedBox(height: AdminSpacing.lg),
                    const _SessionBar(card: true),
                    for (final group in ['Content Expert', 'Admin']) ...[
                      const SizedBox(height: AdminSpacing.section),
                      Padding(
                        padding: const EdgeInsets.only(left: AdminSpacing.sm),
                        child: Text(
                          _groupLabels[group] ?? group.toUpperCase(),
                          style: AdminTypography.kicker(context).copyWith(
                            color: AdminColors.resolve(
                              context,
                              AdminColors.muted,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AdminSpacing.sm),
                      for (final section in adminSections.where(
                        (s) => s.group == group,
                      ))
                        _NavItem(
                          title: section.title,
                          icon:
                              _sectionIcons[section.path] ??
                              CupertinoIcons.circle,
                          active: _active(section),
                          onPressed: () => context.go(section.path),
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

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.title,
    required this.icon,
    required this.active,
    required this.onPressed,
  });
  final String title;
  final IconData icon;
  final bool active;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    final foreground = AdminColors.resolve(
      context,
      active ? AdminColors.tabSelected : AdminColors.ink,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Semantics(
        selected: active,
        button: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: active
                ? AdminColors.resolve(context, AdminColors.tabIndicator)
                : null,
            borderRadius: BorderRadius.circular(AdminRadius.input),
            border: active
                ? Border.all(
                    color: AdminColors.resolve(context, AdminColors.line),
                  )
                : null,
          ),
          child: CupertinoButton(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(
              horizontal: AdminSpacing.md,
              vertical: 12,
            ),
            onPressed: onPressed,
            child: Row(
              children: [
                Icon(icon, size: 18, color: foreground),
                const SizedBox(width: AdminSpacing.md),
                Expanded(
                  child: Text(
                    title,
                    style: AdminTypography.body(context).copyWith(
                      fontSize: 14,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      color: foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionBar extends ConsumerWidget {
  const _SessionBar({this.card = false});
  final bool card;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(adminAccountProvider).asData?.value;
    final action = ref.watch(authActionProvider);
    final links = Wrap(
      spacing: AdminSpacing.sm,
      children: [
        CupertinoButton(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          onPressed: () => ref.invalidate(adminAccountProvider),
          child: Text('Kiểm tra quyền', style: _link(context)),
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
          child: Text('Đăng xuất', style: _link(context)),
        ),
        const AdminThemeSelector(key: ValueKey('admin-theme-selector')),
      ],
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          account?.name ?? 'Tài khoản',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AdminTypography.bodyStrong(context),
        ),
        Text(
          account?.canPublish == true ? 'Chuyên gia nội dung' : 'Quản trị viên',
          style: AdminTypography.caption(context),
        ),
        links,
        if (action.message case final message?)
          Text(message, style: AdminTypography.caption(context)),
      ],
    );
    if (!card) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AdminSpacing.lg,
          vertical: AdminSpacing.sm,
        ),
        child: Align(alignment: Alignment.centerLeft, child: content),
      );
    }
    return Container(
      padding: const EdgeInsets.all(AdminSpacing.md),
      decoration: BoxDecoration(
        color: AdminColors.resolve(context, AdminColors.paper),
        borderRadius: BorderRadius.circular(AdminRadius.input),
        border: Border.all(
          color: AdminColors.resolve(context, AdminColors.line),
        ),
      ),
      child: content,
    );
  }

  TextStyle _link(BuildContext context) =>
      AdminTypography.caption(context).copyWith(
        fontWeight: FontWeight.w600,
        color: AdminColors.resolve(context, AdminColors.primary),
      );
}
