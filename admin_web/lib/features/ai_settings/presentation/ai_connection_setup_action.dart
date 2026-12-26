import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/admin_widgets.dart';
import '../ai_connection_setup_provider.dart';
import '../domain/ai_models.dart';
import '../domain/ai_forms.dart';

class AiConnectionSetupAction extends ConsumerStatefulWidget {
  const AiConnectionSetupAction({
    super.key,
    required this.item,
    this.initialId,
  });
  final AiRecord item;
  final String? initialId;
  @override
  ConsumerState<AiConnectionSetupAction> createState() => _SetupActionState();
}

class _SetupActionState extends ConsumerState<AiConnectionSetupAction> {
  String requestKey = aiUuid();
  @override
  void initState() {
    super.initState();
    if (widget.initialId case final id?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref
              .read(aiConnectionSetupProvider(widget.item.id).notifier)
              .resume(id);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(aiConnectionSetupProvider(widget.item.id));
    final result = state.result;
    final enabled = widget.item.flag('enabled_for_app');
    final unavailable =
        ['RETIRED', 'REVOKED'].contains(widget.item.status) ||
        widget.item.text('credential_state') == 'REVOKED';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (state.error case final error?)
          AdminToastNotice(error, tone: AdminNoticeTone.error),
        if (result != null && !result.pending && result.status == 'FAILED')
          AdminToastNotice(result.message, tone: AdminNoticeTone.error),
        if (result != null || enabled) ...[
          Row(
            children: [
              if (state.busy)
                const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  enabled ? LucideIcons.circleCheck : LucideIcons.info,
                  size: 17,
                ),
              const SizedBox(width: KiteSpace.sm),
              Expanded(
                child: Text(
                  enabled ? 'Đang dùng trong ứng dụng' : result!.message,
                  style: KiteText.of(context).muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: KiteSpace.md),
        ],
        Wrap(
          spacing: KiteSpace.sm,
          runSpacing: KiteSpace.sm,
          children: [
            AdminButton(
              'Kiểm tra và bật',
              compact: true,
              leading: const Icon(LucideIcons.plugZap, size: 16),
              onPressed: state.busy || enabled || unavailable
                  ? null
                  : () {
                      if (result != null && !result.pending) {
                        requestKey = aiUuid();
                      }
                      ref
                          .read(
                            aiConnectionSetupProvider(widget.item.id).notifier,
                          )
                          .start(requestKey);
                    },
            ),
            if (state.error != null && result != null)
              AdminButton(
                'Tải lại trạng thái',
                compact: true,
                onPressed: () => ref
                    .read(aiConnectionSetupProvider(widget.item.id).notifier)
                    .resume(result.id),
              ),
          ],
        ),
        if (!enabled && !unavailable) ...[
          const SizedBox(height: KiteSpace.sm),
          Text(
            'Kiểm tra API thật bằng dữ liệu mẫu. Chỉ bật khi đủ điều kiện sử dụng.',
            style: KiteText.of(context).muted,
          ),
        ],
      ],
    );
  }
}
