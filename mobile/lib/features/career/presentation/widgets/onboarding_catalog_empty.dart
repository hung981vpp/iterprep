import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../../core/theme/app_theme.dart';

/// A centered catalog notice; loading failures never imply an empty catalog.
class OnboardingCatalogEmpty extends StatelessWidget {
  const OnboardingCatalogEmpty({super.key, required this.onRetry})
    : message =
          'Chưa có khung năng lực được công bố cho mục tiêu này. '
          'Bạn có thể chọn cấp độ khác hoặc quay lại sau.',
      loadFailed = false;

  const OnboardingCatalogEmpty.loadFailure({
    super.key,
    required this.message,
    required this.onRetry,
  }) : loadFailed = true;

  final VoidCallback onRetry;
  final String message;
  final bool loadFailed;

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.resolve(context, AppColors.headingInk);
    final muted = AppColors.resolve(context, AppColors.muted);
    final largeText = MediaQuery.textScalerOf(context).scale(13) > 20;
    final compact = MediaQuery.sizeOf(context).height < 700 || largeText;
    return Padding(
      key: ValueKey(
        loadFailed ? 'onboarding-catalog-error' : 'onboarding-catalog-empty',
      ),
      padding: EdgeInsets.fromLTRB(
        12,
        compact ? 12 : 28,
        12,
        compact ? 12 : 28,
      ),
      child: Column(
        children: [
          ExcludeSemantics(
            child: SizedBox(
              key: ValueKey(
                loadFailed
                    ? 'onboarding-error-illustration'
                    : 'onboarding-catalog-illustration',
              ),
              width: compact ? (largeText ? 108 : 144) : 216,
              height: compact ? (largeText ? 80 : 106) : 160,
              child: CustomPaint(
                painter: _CatalogIllustration(
                  ink: ink,
                  line: AppColors.resolve(context, AppColors.line),
                  tint: AppColors.resolve(context, AppColors.tint),
                  surface: AppColors.resolve(context, AppColors.surface),
                  accent: AppColors.resolve(context, AppColors.brandTerracotta),
                ),
              ),
            ),
          ),
          SizedBox(height: compact ? 12 : 24),
          Text(
            loadFailed
                ? 'Chưa tải được danh mục'
                : 'Mục tiêu này chưa sẵn sàng',
            textAlign: TextAlign.center,
            style: heading(19).copyWith(color: ink),
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.7, color: muted),
          ),
          SizedBox(height: compact ? 12 : 20),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            color: AppColors.resolve(context, AppColors.interactiveSecondary),
            borderRadius: BorderRadius.circular(24),
            onPressed: () {
              // A long notice may have scrolled; reveal the refreshed catalog at its start.
              Scrollable.maybeOf(context)?.position.jumpTo(0);
              onRetry();
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(CupertinoIcons.arrow_clockwise, size: 16, color: ink),
                const SizedBox(width: 8),
                Text(
                  'Tải lại',
                  style: TextStyle(
                    fontFamily: AppTypography.family,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Decorative vectors stay crisp without a remote image or additional asset.
class _CatalogIllustration extends CustomPainter {
  const _CatalogIllustration({
    required this.ink,
    required this.line,
    required this.tint,
    required this.surface,
    required this.accent,
  });

  final Color ink, line, tint, surface, accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 216, size.height / 160);
    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawOval(
      const Rect.fromLTWH(32, 12, 152, 136),
      Paint()..color = tint.withValues(alpha: .6),
    );
    canvas.drawOval(
      const Rect.fromLTWH(38, 138, 146, 8),
      Paint()..color = line.withValues(alpha: .25),
    );
    // Offset sheets behind the notebook.
    canvas.save();
    canvas.translate(102, 80);
    canvas.rotate(-.12);
    final sheet = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-52, -52, 92, 112),
      const Radius.circular(10),
    );
    canvas.drawRRect(sheet, Paint()..color = surface);
    canvas.drawRRect(sheet, stroke);
    canvas.restore();
    final book = RRect.fromRectAndRadius(
      const Rect.fromLTWH(62, 24, 94, 112),
      const Radius.circular(10),
    );
    canvas.drawRRect(book, Paint()..color = surface);
    canvas.drawRRect(book, stroke);
    canvas.drawLine(const Offset(76, 25), const Offset(76, 135), stroke);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(89, 42, 26, 7),
        const Radius.circular(3),
      ),
      Paint()..color = accent.withValues(alpha: .55),
    );
    for (final (y, width) in [(63.0, 46.0), (74.0, 37.0), (85.0, 24.0)]) {
      canvas.drawLine(Offset(89, y), Offset(89 + width, y), stroke);
    }
    // A magnifying glass, rather than a success or loading indicator.
    canvas.drawLine(
      const Offset(157, 115),
      const Offset(180, 138),
      Paint()
        ..color = accent
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(const Offset(142, 100), 27, Paint()..color = surface);
    canvas.drawCircle(
      const Offset(142, 100),
      22,
      Paint()..color = tint.withValues(alpha: .65),
    );
    canvas.drawCircle(
      const Offset(142, 100),
      27,
      stroke..color = ink.withValues(alpha: .8),
    );
    canvas.drawArc(
      const Rect.fromLTWH(125, 83, 34, 34),
      3.4,
      1.0,
      false,
      stroke..color = surface,
    );
    // Small editorial accents, with no implied progress or readiness.
    stroke.color = accent.withValues(alpha: .7);
    canvas.drawLine(const Offset(37, 49), const Offset(37, 59), stroke);
    canvas.drawLine(const Offset(32, 54), const Offset(42, 54), stroke);
    canvas.drawCircle(const Offset(176, 40), 3, Paint()..color = line);
    canvas.drawCircle(const Offset(34, 111), 2, Paint()..color = accent);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CatalogIllustration oldDelegate) =>
      ink != oldDelegate.ink ||
      line != oldDelegate.line ||
      tint != oldDelegate.tint ||
      surface != oldDelegate.surface ||
      accent != oldDelegate.accent;
}
