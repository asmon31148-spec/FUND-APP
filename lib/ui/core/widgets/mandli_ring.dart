import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';

/// Signature Mandli Ring graphic. Each segment represents a cycle.
class MandliRing extends StatelessWidget {
  const MandliRing({
    super.key,
    this.size = 148,
    this.strokeWidth = 16,
    this.totalSegments = 10,
    this.paidSegments = 4,
    this.dueSegments = 1,
    this.centerChild,
  });

  final double size;
  final double strokeWidth;
  final int totalSegments;
  final int paidSegments;
  final int dueSegments;
  final Widget? centerChild;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _MandliRingPainter(
              strokeWidth: strokeWidth,
              totalSegments: totalSegments,
              paidSegments: paidSegments,
              dueSegments: dueSegments,
            ),
          ),
          ?centerChild,
        ],
      ),
    );
  }
}

class _MandliRingPainter extends CustomPainter {
  const _MandliRingPainter({
    required this.strokeWidth,
    required this.totalSegments,
    required this.paidSegments,
    required this.dueSegments,
  });

  final double strokeWidth;
  final int totalSegments;
  final int paidSegments;
  final int dueSegments;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    const gapRadians = 0.05;
    final segmentAngle = (2 * math.pi) / totalSegments;
    final sweepAngle = math.max(0.05, segmentAngle - gapRadians);
    const startOffset = -math.pi / 2;

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < totalSegments; i++) {
      if (i < paidSegments) {
        paint.color = MandliColors.jade;
      } else if (i < paidSegments + dueSegments) {
        paint.color = MandliColors.marigold;
      } else {
        paint.color = MandliColors.ringTrack;
      }

      final startAngle = startOffset + (i * segmentAngle) + (gapRadians / 2);
      canvas.drawArc(rect, startAngle, sweepAngle, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MandliRingPainter oldDelegate) {
    return oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.totalSegments != totalSegments ||
        oldDelegate.paidSegments != paidSegments ||
        oldDelegate.dueSegments != dueSegments;
  }
}
