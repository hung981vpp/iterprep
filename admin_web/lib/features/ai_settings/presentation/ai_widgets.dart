import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/admin_api.dart';
import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../ai_settings_providers.dart';

abstract final class AiColors {
  static bool dark(BuildContext c) =>
      CupertinoTheme.brightnessOf(c) == Brightness.dark;
  static Color paper(BuildContext c) =>
      AdminColors.resolve(c, AdminColors.paper);
  static Color line(BuildContext c) => AdminColors.resolve(c, AdminColors.line);
  static Color muted(BuildContext c) =>
      AdminColors.resolve(c, AdminColors.muted);
  static Color accent(BuildContext c) =>
      AdminColors.resolve(c, AdminColors.primary);
}

String aiLabel(String code) =>
    const {
      'GENERATION': 'Sinh nội dung',
      'EMBEDDING': 'Embedding',
      'DRAFT': 'Bản nháp',
      'VERIFIED': 'Đã xác minh',
      'RETIRED': 'Ngừng sử dụng',
      'REVOKED': 'Đã thu hồi',
      'ACTIVE': 'Đang áp dụng',
      'READY': 'Build hoàn tất',
      'AVAILABLE': 'Đã chấp nhận index',
      'BUILDING': 'Đang xây dựng',
      'QUEUED': 'Đang chờ',
      'RUNNING': 'Đang chạy',
      'SUCCEEDED': 'Hoàn tất',
      'FAILED': 'Thất bại',
      'CANCELLED': 'Đã hủy',
      'EXPIRED': 'Hết hạn',
      'runtime_v2': 'Runtime AI v2',
      'derived_index': 'Embedding index',
      'live_compatibility': 'Tương thích live',
      'UNKNOWN': 'Chưa xác định',
      'NOT_RUN': 'Chưa kiểm tra',
      'PASS': 'Đạt kiểm tra',
      'BLOCKED': 'Bị chặn',
      'LIVE_COMPATIBILITY': 'Tương thích live',
      'SYNTHETIC_CONTRACT': 'Dữ liệu kiểm thử tổng hợp',
      'STAGED': 'Khóa đang chờ',
      'USABLE': 'Khóa còn hiệu lực',
      'COPY_ONLY': 'Chỉ tái sử dụng vector',
      'MIXED': 'Tái sử dụng và embed phần thiếu',
      'EMBED_ALL': 'Embed toàn bộ',
      'A6_LIVE_ACCEPTANCE_REQUIRED': 'Chờ nghiệm thu live A6',
      'LIVE_VERIFICATION_REQUIRED': 'Chưa có xác minh live hợp lệ',
      'LIVE_CHECK_REQUIRED': 'Cần kiểm tra live riêng',
      'POLICY_BOOTSTRAP_REQUIRED': 'Operator cần cấu hình policy trước',
      'POLICY_UNAVAILABLE': 'Policy thiếu, hết hạn hoặc bị thu hồi',
      'A6_AUTHORIZATION_REQUIRED': 'Cần cấp quyền kiểm tra ở A6',
      'synthetic_contract_only':
          'Chỉ kiểm tra hợp đồng tổng hợp; không xác minh live',
      'probe_succeeded': 'Probe hoàn tất; không phải thẩm định chất lượng AI',
      'outcome_unknown': 'Kết quả external call chưa xác định',
      'provider_failed': 'Provider không đáp ứng hợp đồng',
    }[code] ??
    code;

class AiCard extends StatelessWidget {
  const AiCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AdminSpacing.xl),
    margin: const EdgeInsets.only(bottom: AdminSpacing.lg),
    decoration: BoxDecoration(
      color: AiColors.paper(context),
      border: Border.all(color: AiColors.line(context)),
      borderRadius: BorderRadius.circular(AdminRadius.card),
    ),
    child: child,
  );
}

class AiButton extends StatelessWidget {
  const AiButton(this.label, {super.key, this.onPressed, this.primary = false});
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;
    final fill = AdminColors.resolve(
      context,
      disabled
          ? AdminColors.disabledFill
          : primary
          ? AdminColors.interactivePrimary
          : AdminColors.interactiveSecondary,
    );
    final foreground = AdminColors.resolve(
      context,
      disabled
          ? AdminColors.disabledInk
          : primary
          ? AdminColors.onInteractivePrimary
          : AdminColors.onInteractiveSecondary,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AdminRadius.input),
        border: primary && !disabled
            ? null
            : Border.all(
                color: AdminColors.resolve(
                  context,
                  disabled
                      ? AdminColors.disabledBorder
                      : AdminColors.interactiveSecondaryBorder,
                ),
              ),
      ),
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        color: fill,
        disabledColor: fill,
        borderRadius: BorderRadius.circular(AdminRadius.input),
        onPressed: onPressed,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.max(
              80,
              math.min(
                320,
                MediaQuery.sizeOf(context).width -
                    (MediaQuery.sizeOf(context).width < 900 ? 128 : 420),
              ),
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: AdminTypography.button(foreground).copyWith(fontSize: 14),
          ),
        ),
      ),
    );
  }
}

class AiStatus extends StatelessWidget {
  const AiStatus(this.value, {super.key});
  final String value;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      border: Border.all(color: AiColors.line(context)),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      aiLabel(value.isEmpty ? 'UNKNOWN' : value),
      style: TextStyle(
        fontSize: 12,
        color: AiColors.accent(context),
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class AiMeta extends StatelessWidget {
  const AiMeta(this.label, this.value, {super.key});
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: AiColors.muted(context)),
        ),
        Text(value.isEmpty ? 'Chưa có thông tin' : value),
      ],
    ),
  );
}

class AiNotice extends StatelessWidget {
  const AiNotice(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => AiCard(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          CupertinoIcons.info_circle,
          size: 19,
          color: AiColors.accent(context),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

class AiPageFrame extends ConsumerWidget {
  const AiPageFrame({
    super.key,
    required this.title,
    required this.children,
    this.actions = const [],
  });
  final String title;
  final List<Widget> children, actions;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(aiAdminProvider)) {
      return const AdminPage(
        title: 'Quyền quản trị AI',
        children: [
          FeedbackPanel(
            'Chỉ quản trị viên được phép quản lý provider, khóa và cấu hình AI.',
          ),
        ],
      );
    }
    return SingleChildScrollView(
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 20 : 36),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1140),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'ITERPREP · CẤU HÌNH AI',
                style: AdminTypography.kicker(context),
              ),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                child: Text(title, style: AdminTypography.display(context)),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in const {
                    '/settings/ai': 'Tổng quan',
                    '/settings/ai/providers': 'Provider',
                    '/settings/ai/configs': 'Phiên bản vận hành',
                    '/settings/ai/indexes': 'Embedding index',
                    '/settings/ai/jobs': 'Tra cứu tác vụ',
                  }.entries)
                    AiButton(e.value, onPressed: () => context.go(e.key)),
                ],
              ),
              const SizedBox(height: 20),
              const AiNotice(
                'Activation đang khóa khi thiếu signed grants, exact evidence hoặc index đủ điều kiện. TEST chỉ dùng fixture cô lập, không chứng minh tương thích live hoặc chất lượng ngữ nghĩa AI.',
              ),
              if (actions.isNotEmpty) ...[
                Wrap(spacing: 10, runSpacing: 10, children: actions),
                const SizedBox(height: 20),
              ],
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class AiAsync<T> extends StatelessWidget {
  const AiAsync(
    this.value, {
    super.key,
    required this.data,
    required this.retry,
  });
  final AsyncValue<T> value;
  final Widget Function(T) data;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => value.when(
    loading: () => const AiCard(
      child: Row(
        children: [
          CupertinoActivityIndicator(),
          SizedBox(width: 12),
          Expanded(child: Text('Đang tải cấu hình…')),
        ],
      ),
    ),
    error: (error, stack) => AiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            error is ApiFailure && error.status == 403
                ? 'Không có quyền quản trị AI.'
                : error is ApiFailure && error.status == 503
                ? 'Dịch vụ cấu hình chưa khả dụng.'
                : errorMessage(error),
          ),
          const SizedBox(height: 12),
          AiButton('Thử lại', onPressed: retry),
        ],
      ),
    ),
    data: data,
  );
}
