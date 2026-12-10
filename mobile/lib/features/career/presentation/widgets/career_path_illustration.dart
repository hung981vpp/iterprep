import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../../core/theme/app_theme.dart';

/// A small native illustration: a growing plant and a branching career path.
class CareerPathIllustration extends StatelessWidget {
  const CareerPathIllustration({super.key, required this.step});
  final int step;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      height: MediaQuery.sizeOf(context).height < 500 ? 60 : 76,
      margin: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        color: AppColors.resolve(context, AppColors.tint).withValues(alpha: .7),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.resolve(context, AppColors.line)),
      ),
      child: CustomPaint(
        painter: _PathPainter(
          step: step,
          ink: AppColors.resolve(context, AppColors.muted),
          sage: AppColors.resolve(context, AppColors.success),
          paper: AppColors.resolve(context, AppColors.surface),
        ),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

class _PathPainter extends CustomPainter {
  const _PathPainter({
    required this.step,
    required this.ink,
    required this.sage,
    required this.paper,
  });
  final int step;
  final Color ink, sage, paper;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 350, size.height / 100);
    final stroke = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final route = Path()
      ..moveTo(72, 77)
      ..cubicTo(99, 77, 105, 39, 143, 42)
      ..cubicTo(181, 44, 196, 50, 215, 28)
      ..quadraticBezierTo(230, 13, 260, 22);
    final branch = Path()
      ..moveTo(175, 43)
      ..cubicTo(207, 43, 216, 78, 260, 78);
    for (final path in [route, branch]) {
      for (final metric in path.computeMetrics()) {
        for (double distance = 0; distance < metric.length; distance += 5) {
          canvas.drawPath(metric.extractPath(distance, distance + 2), stroke);
        }
      }
    }
    // Leaves and a terracotta pot, drawn as vectors at every screen density.
    canvas.drawLine(const Offset(45, 63), const Offset(45, 32), stroke);
    for (final leaf in [
      Path()
        ..moveTo(45, 48)
        ..quadraticBezierTo(25, 47, 27, 32)
        ..quadraticBezierTo(44, 32, 45, 48),
      Path()
        ..moveTo(45, 42)
        ..quadraticBezierTo(44, 25, 61, 26)
        ..quadraticBezierTo(61, 39, 45, 42),
      Path()
        ..moveTo(45, 60)
        ..quadraticBezierTo(28, 59, 31, 47)
        ..quadraticBezierTo(44, 47, 45, 60),
    ]) {
      canvas.drawPath(leaf, Paint()..color = sage.withValues(alpha: .35));
      canvas.drawPath(leaf, stroke);
    }
    final pot = Path()
      ..moveTo(34, 64)
      ..lineTo(57, 64)
      ..lineTo(53, 79)
      ..lineTo(38, 79)
      ..close();
    canvas.drawPath(pot, Paint()..color = const Color(0xFFC89173));
    canvas.drawPath(pot, stroke);
    for (final (index, point) in [
      const Offset(78, 77),
      const Offset(168, 43),
      const Offset(263, 22),
      const Offset(263, 78),
    ].indexed) {
      final active = index <= step;
      if (index == 1) {
        final box = RRect.fromRectAndRadius(
          Rect.fromCenter(center: point, width: 29, height: 24),
          const Radius.circular(7),
        );
        canvas.drawRRect(
          box,
          Paint()..color = active ? sage.withValues(alpha: .4) : paper,
        );
        canvas.drawRRect(box, stroke);
        canvas.drawLine(
          point + const Offset(-7, -3),
          point + const Offset(-10, 0),
          stroke,
        );
        canvas.drawLine(
          point + const Offset(-10, 0),
          point + const Offset(-7, 3),
          stroke,
        );
        canvas.drawLine(
          point + const Offset(7, -3),
          point + const Offset(10, 0),
          stroke,
        );
        canvas.drawLine(
          point + const Offset(10, 0),
          point + const Offset(7, 3),
          stroke,
        );
      } else {
        canvas.drawCircle(
          point,
          6,
          Paint()
            ..color = active
                ? const Color(0xFFC89173)
                : sage.withValues(alpha: .25),
        );
        canvas.drawCircle(point, 6, stroke);
      }
    }
    for (final point in [const Offset(308, 32), const Offset(303, 69)]) {
      canvas.drawLine(
        point + const Offset(-3, 0),
        point + const Offset(3, 0),
        stroke,
      );
      canvas.drawLine(
        point + const Offset(0, -3),
        point + const Offset(0, 3),
        stroke,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PathPainter oldDelegate) =>
      step != oldDelegate.step ||
      ink != oldDelegate.ink ||
      sage != oldDelegate.sage ||
      paper != oldDelegate.paper;
}
