import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../core/theme/app_theme.dart';

/// Decorative reading scene, unrelated to plan completion or readiness.
class LearningJourneyIllustration extends StatelessWidget {
  const LearningJourneyIllustration({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height < 500 ? 95 : 145,
        child: CustomPaint(
          painter: _ReadingPainter(
            accent: AppColors.resolve(context, AppColors.primary),
            paper: AppColors.resolve(context, AppColors.surface),
            line: AppColors.resolve(context, AppColors.line),
            soft: AppColors.resolve(context, AppColors.tint),
          ),
        ),
      ),
    ),
  );
}

class _ReadingPainter extends CustomPainter {
  const _ReadingPainter({
    required this.accent,
    required this.paper,
    required this.line,
    required this.soft,
  });
  final Color accent, paper, line, soft;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 300, size.height / 170);
    canvas.save();
    canvas.translate(
      (size.width - 300 * scale) / 2,
      (size.height - 170 * scale) / 2,
    );
    canvas.scale(scale);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawOval(
      const Rect.fromLTWH(62, 18, 178, 135),
      Paint()..color = accent.withValues(alpha: .09),
    );
    canvas.drawOval(
      const Rect.fromLTWH(40, 143, 226, 12),
      Paint()..color = line.withValues(alpha: .25),
    );
    // The dotted path is illustrative, not a learner's progress indicator.
    final route = Path()
      ..moveTo(89, 38)
      ..cubicTo(124, 8, 168, 15, 203, 31);
    for (final metric in route.computeMetrics()) {
      for (double distance = 0; distance < metric.length; distance += 8) {
        canvas.drawPath(
          metric.extractPath(distance, math.min(distance + 3, metric.length)),
          stroke..color = accent.withValues(alpha: .5),
        );
      }
    }
    canvas.drawCircle(const Offset(89, 38), 3, Paint()..color = accent);
    canvas.drawCircle(const Offset(203, 31), 3, Paint()..color = accent);
    // Two facing pages, with a visible spine and layered cover.
    final left = Path()
      ..moveTo(150, 61)
      ..cubicTo(125, 43, 92, 43, 65, 55)
      ..lineTo(65, 131)
      ..cubicTo(96, 119, 125, 121, 150, 139)
      ..close();
    final right = Path()
      ..moveTo(150, 61)
      ..cubicTo(175, 43, 207, 43, 234, 55)
      ..lineTo(234, 131)
      ..cubicTo(203, 119, 175, 121, 150, 139)
      ..close();
    for (final page in [left, right]) {
      canvas.save();
      canvas.translate(0, 6);
      canvas.drawPath(page, Paint()..color = accent.withValues(alpha: .65));
      canvas.restore();
      canvas.drawPath(page, Paint()..color = paper);
      canvas.drawPath(page, stroke..color = line);
    }
    canvas.drawLine(
      const Offset(150, 61),
      const Offset(150, 139),
      stroke..color = accent,
    );
    for (final y in [73.0, 87.0, 101.0, 115.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(81, y)
          ..quadraticBezierTo(109, y - 6, 134, y + 5),
        stroke..color = line,
      );
      canvas.drawPath(
        Path()
          ..moveTo(166, y + 5)
          ..quadraticBezierTo(190, y - 6, 218, y),
        stroke,
      );
    }
    // Bookmark, pencil and a small plant keep the scene warm and tactile.
    canvas.drawPath(
      Path()
        ..moveTo(190, 49)
        ..lineTo(201, 50)
        ..lineTo(201, 83)
        ..lineTo(195, 78)
        ..lineTo(190, 83)
        ..close(),
      Paint()..color = accent,
    );
    canvas.save();
    canvas.translate(52, 114);
    canvas.rotate(.35);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-3, -31, 7, 48),
        const Radius.circular(3),
      ),
      Paint()..color = accent,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-3, 16)
        ..lineTo(4, 16)
        ..lineTo(.5, 25)
        ..close(),
      Paint()..color = line,
    );
    canvas.restore();
    canvas.drawLine(
      const Offset(254, 129),
      const Offset(254, 89),
      stroke..color = accent,
    );
    for (final leaf in [
      Path()
        ..moveTo(254, 108)
        ..quadraticBezierTo(235, 106, 238, 92)
        ..quadraticBezierTo(253, 93, 254, 108),
      Path()
        ..moveTo(254, 104)
        ..quadraticBezierTo(253, 86, 271, 85)
        ..quadraticBezierTo(271, 101, 254, 104),
    ]) {
      canvas.drawPath(leaf, Paint()..color = soft);
      canvas.drawPath(leaf, stroke..color = accent);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(243, 128, 25, 22),
        const Radius.circular(5),
      ),
      Paint()..color = accent,
    );
    for (final point in [const Offset(45, 58), const Offset(245, 47)]) {
      canvas.drawLine(
        point - const Offset(4, 0),
        point + const Offset(4, 0),
        stroke..color = accent.withValues(alpha: .65),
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
  bool shouldRepaint(_ReadingPainter old) =>
      accent != old.accent ||
      paper != old.paper ||
      line != old.line ||
      soft != old.soft;
}
