import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/admin_api.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../ai_connection_check_provider.dart';
import '../domain/ai_models.dart';

class AiConnectionCheckAction extends ConsumerWidget {
  const AiConnectionCheckAction({super.key, required this.item});
  final AiRecord item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(aiConnectionCheckProvider(item.id));
    final unavailable =
        ['RETIRED', 'REVOKED'].contains(item.status) ||
        item.text('credential_state') == 'REVOKED';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (state.error case final error?)
          AdminToastNotice(
            error is ApiFailure
                ? error.message
                : 'Chưa kiểm tra được kết nối. Vui lòng thử lại.',
            tone: AdminNoticeTone.error,
          ),
        if (state.value != null && !state.isLoading && !state.hasError)
          const AdminToastNotice(
            'Kết nối thành công.',
            tone: AdminNoticeTone.success,
          ),
        AdminButton(
          'Kiểm tra kết nối',
          compact: true,
          leading: state.isLoading
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(LucideIcons.plugZap, size: 16),
          onPressed: state.isLoading || unavailable
              ? null
              : () => ref
                    .read(aiConnectionCheckProvider(item.id).notifier)
                    .check(),
        ),
        const SizedBox(height: KiteSpace.sm),
        Text(
          'Kiểm tra địa chỉ, API key và model đã chọn.',
          style: KiteText.of(context).muted,
        ),
      ],
    );
  }
}
