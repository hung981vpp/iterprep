import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../domain/account_profile.dart';
import '../profile_providers.dart';
import 'account_controller.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(accountProfileProvider);
    return AppPage(
      title: 'Tài khoản',
      compact: true,
      back: true,
      children: profile.when(
        loading: () => [const Text('Đang tải tài khoản…')],
        error: (e, _) => [
          Notice(e is ApiFailure ? e.message : 'Chưa tải được tài khoản.'),
          ActionButton(
            'Thử lại',
            onPressed: () => ref.invalidate(accountProfileProvider),
          ),
        ],
        data: (account) => account == null
            ? [
                const Notice('Đăng nhập để xem tài khoản.'),
                ActionButton(
                  'Đăng nhập',
                  onPressed: () => context.go('/login'),
                ),
              ]
            : [_NameForm(key: ValueKey(account.id), account: account)],
      ),
    );
  }
}

class _NameForm extends ConsumerStatefulWidget {
  const _NameForm({super.key, required this.account});
  final AccountProfile account;
  @override
  ConsumerState<_NameForm> createState() => _NameFormState();
}

class _NameFormState extends ConsumerState<_NameForm> {
  late final TextEditingController name = TextEditingController(
    text: widget.account.displayName,
  );
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final edit = ref.watch(accountEditProvider);
    return PaperCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.account.email != null) MutedText(widget.account.email!),
          const SizedBox(height: 20),
          Text('Tên hiển thị', style: AppTypography.bodyStrong(context)),
          const SizedBox(height: 8),
          CupertinoTextField(
            controller: name,
            enabled: !edit.saving,
            maxLength: 120,
            textCapitalization: TextCapitalization.words,
            padding: const EdgeInsets.all(16),
            placeholder: 'Tên của bạn',
            decoration: appFieldDecoration(context, enabled: !edit.saving),
            style: AppTypography.body(context),
            placeholderStyle: AppTypography.body(context).copyWith(
              color: AppColors.resolve(context, AppColors.disabledInk),
            ),
          ),
          if (edit.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Notice(edit.error!, tone: NoticeTone.error),
            ),
          const SizedBox(height: 24),
          ActionButton(
            'Lưu tên',
            busy: edit.saving,
            onPressed: () async {
              final saved = await ref
                  .read(accountEditProvider.notifier)
                  .save(name.text);
              if (saved && context.mounted) {
                await showMessage(
                  context,
                  'Đã lưu',
                  'Tên hiển thị đã được cập nhật.',
                );
              }
            },
          ),
        ],
      ),
    );
  }
}
