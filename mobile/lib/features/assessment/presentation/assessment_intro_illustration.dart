import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../core/theme/app_theme.dart';

/// Decorative notebook and compass; no scores, completion or ability implied.
class AssessmentIntroIllustration extends StatelessWidget {
  const AssessmentIntroIllustration({super.key, required this.height});
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: SizedBox(
        height: height,
        child: CustomPaint(
          painter: _NotebookPainter(
            accent: AppColors.resolve(context, AppColors.primary),
            paper: AppColors.resolve(context, AppColors.surface),
            soft: AppColors.resolve(context, AppColors.tint),
            ink: AppColors.resolve(context, AppColors.headingInk),
            line: AppColors.resolve(context, AppColors.line),
          ),
        ),
      ),
    ),
  );
}

class _NotebookPainter extends CustomPainter {
  const _NotebookPainter({
    required this.accent,
    required this.paper,
    required this.soft,
    required this.ink,
    required this.line,
  });
  final Color accent, paper, soft, ink, line;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 300, size.height / 160);
    canvas.save();
    canvas.translate(
      (size.width - 300 * scale) / 2,
      (size.height - 160 * scale) / 2,
    );
    canvas.scale(scale);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawOval(
      const Rect.fromLTWH(54, 14, 198, 134),
      Paint()..color = accent.withValues(alpha: .09),
    );
    canvas.drawArc(
      const Rect.fromLTWH(40, 6, 224, 150),
      -.5,
      2.5,
      false,
      stroke..color = accent.withValues(alpha: .22),
    );

    // Offset paper sheets and a terracotta spine.
    canvas.save();
    canvas.translate(150, 82);
    canvas.rotate(-.12);
    final sheet = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-53, -64, 112, 130),
      const Radius.circular(14),
    );
    canvas.drawRRect(sheet.shift(const Offset(8, 5)), Paint()..color = soft);
    canvas.drawRRect(sheet.shift(const Offset(8, 5)), stroke..color = line);
    canvas.drawRRect(sheet, Paint()..color = paper);
    canvas.drawRRect(sheet, stroke..color = line);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-53, -64, 10, 130),
        const Radius.circular(5),
      ),
      Paint()..color = accent,
    );
    for (final y in [-44.0, -19.0, 6.0, 31.0]) {
      canvas.drawLine(
        Offset(-58, y),
        Offset(-48, y),
        stroke..color = ink.withValues(alpha: .55),
      );
    }
    // Code brackets and lines suggest an assessment, rather than a result.
    final brackets = Path()
      ..moveTo(-10, -41)
      ..lineTo(-21, -32)
      ..lineTo(-10, -23)
      ..moveTo(19, -41)
      ..lineTo(30, -32)
      ..lineTo(19, -23);
    canvas.drawPath(brackets, stroke..color = accent);
    canvas.drawLine(const Offset(10, -43), const Offset(1, -21), stroke);
    for (final (y, end) in [
      (0.0, 34.0),
      (15.0, 22.0),
      (30.0, 31.0),
      (45.0, 8.0),
    ]) {
      canvas.drawLine(Offset(-24, y), Offset(end, y), stroke..color = line);
    }
    canvas.restore();

    // Compass: exploration, not a grade.
    const compass = Offset(214, 111);
    canvas.drawCircle(compass + const Offset(0, 3), 29, Paint()..color = soft);
    canvas.drawCircle(compass, 29, Paint()..color = paper);
    canvas.drawCircle(compass, 29, stroke..color = accent);
    canvas.drawCircle(compass, 21, stroke..color = line);
    canvas.drawPath(
      Path()
        ..moveTo(224, 97)
        ..lineTo(218, 115)
        ..lineTo(204, 125)
        ..lineTo(210, 107)
        ..close(),
      Paint()..color = accent,
    );
    canvas.drawCircle(compass, 3, Paint()..color = paper);

    // Floating question tile.
    canvas.save();
    canvas.translate(72, 59);
    canvas.rotate(-.16);
    final tile = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-23, -23, 46, 46),
      const Radius.circular(14),
    );
    canvas.drawRRect(tile, Paint()..color = accent);
    final question = Path()
      ..moveTo(-7, -7)
      ..cubicTo(-7, -18, 12, -17, 10, -5)
      ..cubicTo(9, 1, 1, 1, 1, 7);
    canvas.drawPath(question, stroke..color = paper);
    canvas.drawCircle(const Offset(1, 14), 1.5, Paint()..color = paper);
    canvas.restore();
    for (final (point, radius) in [
      (const Offset(236, 36), 4.0),
      (const Offset(62, 117), 3.0),
    ]) {
      canvas.drawCircle(
        point,
        radius,
        Paint()..color = accent.withValues(alpha: .35),
      );
    }
    for (final point in [const Offset(244, 65), const Offset(90, 132)]) {
      canvas.drawLine(
        point - const Offset(4, 0),
        point + const Offset(4, 0),
        stroke..color = accent,
      );
      canvas.drawLine(
        point - const Offset(0, 4),
        point + const Offset(0, 4),
        stroke,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_NotebookPainter oldDelegate) =>
      accent != oldDelegate.accent ||
      paper != oldDelegate.paper ||
      soft != oldDelegate.soft ||
      ink != oldDelegate.ink ||
      line != oldDelegate.line;
}
