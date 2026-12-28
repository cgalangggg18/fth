import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A sun over hills and a ploughed field, in a role's colours. Drawn by the
/// app (no picture file), behind the startup and log in screens.
class FarmScenery extends StatelessWidget {
  final RoleTone tone;

  const FarmScenery({super.key, this.tone = RoleTone.farmer});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(painter: _SceneryPainter(tone), child: const SizedBox.expand()),
      );
}

class _SceneryPainter extends CustomPainter {
  final RoleTone tone;

  const _SceneryPainter(this.tone);

  @override
  void paint(Canvas canvas, Size size) {
    final (Color sun, Color back, Color front) = identical(tone, RoleTone.buyer)
        ? (const Color(0xFFFFF0C9), const Color(0xFFFF9A2E), const Color(0xFFFFB45C))
        : identical(tone, RoleTone.logistics)
            ? (const Color(0xFFFFE3A3), const Color(0xFF1C8FD3), const Color(0xFF55B3E6))
            : (const Color(0xFFFFD27A), const Color(0xFF2E7D32), const Color(0xFF43A047));
    final w = size.width, h = size.height;
    Paint fill(Color c) => Paint()..color = c;

    canvas.drawCircle(Offset(w * 0.76, h * 0.30), h * 0.20, fill(sun));
    canvas.drawPath(
      Path()
        ..moveTo(0, h * 0.50)
        ..cubicTo(w * 0.23, h * 0.18, w * 0.51, h * 0.35, w, h * 0.41)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close(),
      fill(back),
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, h * 0.64)
        ..cubicTo(w * 0.33, h * 0.40, w * 0.67, h * 0.62, w, h * 0.54)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close(),
      fill(front),
    );
    final row = Paint()
      ..color = tone.head.withValues(alpha: 0.55)
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    for (final x in const [0.05, 0.28, 0.50, 0.72, 0.95]) {
      canvas.drawLine(Offset(w * 0.5, h * 0.56), Offset(w * x, h * 1.02), row);
    }
  }

  @override
  bool shouldRepaint(_SceneryPainter old) => old.tone != tone;
}
