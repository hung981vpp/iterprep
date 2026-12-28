import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';

/// Presentation for the notification destination. There is no inbox API yet;
/// this state explicitly describes availability rather than a confirmed empty inbox.
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final compact =
        MediaQuery.sizeOf(context).height < 600 ||
        MediaQuery.textScalerOf(context).scale(14) > 20;
    return AppPage(
      title: 'Thông báo',
      compact: true,
      back: true,
      children: [
        Text('Thông báo', style: AppTypography.display(context)),
        SizedBox(height: compact ? 16 : 40),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              children: [
                ExcludeSemantics(
                  child: CustomPaint(
                    size: Size(compact ? 150 : 200, compact ? 132 : 176),
                    painter: _NotificationsIllustration(
                      surface: AppColors.resolve(context, AppColors.surface),
                      tint: AppColors.resolve(context, AppColors.tint),
                      line: AppColors.resolve(context, AppColors.line),
                      ink: AppColors.resolve(context, AppColors.kickerInk),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xxl),
                Text(
                  'Thông báo sắp có mặt',
                  textAlign: TextAlign.center,
                  style: AppTypography.section(context),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Các cập nhật về đánh giá và học tập sẽ được tập hợp tại đây.',
                  textAlign: TextAlign.center,
                  style: AppTypography.body(context).copyWith(
                    color: AppColors.resolve(context, AppColors.muted),
                  ),
                ),
                const SizedBox(height: AppSpacing.xxl),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: ActionButton(
                    'Về Trang chủ',
                    secondary: true,
                    onPressed: () => context.go('/home'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _NotificationsIllustration extends CustomPainter {
  const _NotificationsIllustration({
    required this.surface,
    required this.tint,
    required this.line,
    required this.ink,
  });
  final Color surface, tint, line, ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 200, size.height / 176);
    canvas.drawCircle(const Offset(100, 88), 72, Paint()..color = tint);
    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final card = RRect.fromRectAndRadius(
      const Rect.fromLTWH(51, 16, 98, 140),
      const Radius.circular(22),
    );
    canvas.drawRRect(card, Paint()..color = surface);
    canvas.drawRRect(card, stroke);
    final bell = Path()
      ..moveTo(77, 99)
      ..quadraticBezierTo(83, 91, 83, 78)
      ..lineTo(83, 71)
      ..cubicTo(83, 47, 117, 47, 117, 71)
      ..lineTo(117, 78)
      ..quadraticBezierTo(117, 91, 123, 99)
      ..close();
    canvas.drawPath(bell, Paint()..color = tint);
    canvas.drawPath(
      bell,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawArc(
      const Rect.fromLTWH(93, 98, 14, 14),
      0,
      3.14,
      false,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    canvas.drawLine(
      const Offset(79, 129),
      const Offset(121, 129),
      Paint()
        ..color = line
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      const Offset(88, 140),
      const Offset(112, 140),
      Paint()
        ..color = line
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      const Offset(163, 42),
      6,
      Paint()..color = ink.withValues(alpha: .22),
    );
    canvas.drawCircle(
      const Offset(30, 126),
      4,
      Paint()..color = ink.withValues(alpha: .22),
    );
    canvas.drawLine(const Offset(28, 50), const Offset(38, 50), stroke);
    canvas.drawLine(const Offset(33, 45), const Offset(33, 55), stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_NotificationsIllustration oldDelegate) =>
      surface != oldDelegate.surface ||
      tint != oldDelegate.tint ||
      line != oldDelegate.line ||
      ink != oldDelegate.ink;
}
