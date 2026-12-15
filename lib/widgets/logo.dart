
import 'package:flutter/material.dart';
import '../theme.dart';

class AppLogo extends StatelessWidget {
  final double size;

  const AppLogo({
    super.key,
    this.size = 64,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppTheme.accent,
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: [
          BoxShadow(
            color: AppTheme.accent.withValues(alpha: 0.18),
            blurRadius: size * 0.25,
            offset: Offset(0, size * 0.08),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _RememberLogoPainter(),
      ),
    );
  }
}

class _RememberLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 64;

    final whitePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2 * scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        16 * scale,
        15 * scale,
        32 * scale,
        35 * scale,
      ),
      Radius.circular(5 * scale),
    );

    canvas.drawRRect(rect, whitePaint);

    // Calendar top binding
    canvas.drawLine(
      Offset(23 * scale, 12 * scale),
      Offset(23 * scale, 19 * scale),
      whitePaint,
    );

    canvas.drawLine(
      Offset(41 * scale, 12 * scale),
      Offset(41 * scale, 19 * scale),
      whitePaint,
    );

    // Calendar divider
    canvas.drawLine(
      Offset(17 * scale, 25 * scale),
      Offset(47 * scale, 25 * scale),
      whitePaint,
    );

    // Remember/check mark
    final checkPath = Path()
      ..moveTo(24 * scale, 36 * scale)
      ..lineTo(29 * scale, 41 * scale)
      ..lineTo(40 * scale, 30 * scale);

    canvas.drawPath(checkPath, whitePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
