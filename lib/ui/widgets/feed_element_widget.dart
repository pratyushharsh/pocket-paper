import 'package:flutter/material.dart';

import '../../models/print_elements.dart';

// ─────────────────────────────────────────────────────────────────────────────
// FeedElementWidget — Renders vertical whitespace (line feeds) on the paper.
// CutElementWidget — Renders a perforated "cut" line across the paper.
// ─────────────────────────────────────────────────────────────────────────────

class FeedElementWidget extends StatelessWidget {
  final FeedElement element;

  const FeedElementWidget({super.key, required this.element});

  @override
  Widget build(BuildContext context) {
    // If dotHeight is specified, use precise dot-level spacing.
    // 1 dot ≈ 0.125mm on a 203 DPI printer ≈ 0.35px at screen density.
    if (element.dotHeight != null) {
      return SizedBox(height: element.dotHeight! * 0.35);
    }
    // Each line feed ≈ one text line height on a real thermal printer
    return SizedBox(height: element.lines * 10.0);
  }
}

class CutElementWidget extends StatelessWidget {
  final CutElement element;

  const CutElementWidget({super.key, required this.element});

  @override
  Widget build(BuildContext context) {
    if (element.partial) {
      // Partial cut — just a simple dashed line, no separation
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: CustomPaint(
          size: Size(double.infinity, 16),
          painter: _DashedLinePainter(),
        ),
      );
    }

    // Full cut — dramatic receipt tear with gap
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // ─── Scissors + dashed cut line ──────────────────
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Row(
            children: [
              Icon(Icons.content_cut, size: 14, color: Color(0xFFBDBDBD)),
              SizedBox(width: 4),
              Expanded(
                child: CustomPaint(
                  size: Size(double.infinity, 1),
                  painter: _DashedLinePainter(),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),

        // ─── Bottom zigzag torn edge ─────────────────────
        const CustomPaint(
          size: Size(double.infinity, 10),
          painter: _ZigzagEdgePainter(isTop: false),
        ),

        // ─── Dark gap (space between receipts) ───────────
        Container(
          width: double.infinity,
          height: 32,
          color: const Color(0xFF1A1A2E), // Match scaffold bg
          child: const Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.receipt_long, size: 13, color: Color(0xFF3A4A6C)),
                SizedBox(width: 6),
                Text(
                  '✂ receipt cut',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF3A4A6C),
                    letterSpacing: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),

        // ─── Top zigzag torn edge (next receipt) ─────────
        const CustomPaint(
          size: Size(double.infinity, 10),
          painter: _ZigzagEdgePainter(isTop: true),
        ),
      ],
    );
  }
}

/// Paints a simple perforated dashed line.
class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFBDBDBD)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    const dashWidth = 5.0;
    const dashGap = 3.0;
    var x = 0.0;
    final y = size.height / 2;

    while (x < size.width) {
      canvas.drawLine(Offset(x, y), Offset(x + dashWidth, y), paint);
      x += dashWidth + dashGap;
    }
  }

  @override
  bool shouldRepaint(_DashedLinePainter oldDelegate) => false;
}

/// Paints a zigzag torn paper edge.
/// [isTop] = true  → zigzag at top (start of new receipt)
/// [isTop] = false → zigzag at bottom (end of current receipt)
class _ZigzagEdgePainter extends CustomPainter {
  final bool isTop;

  const _ZigzagEdgePainter({required this.isTop});

  @override
  void paint(Canvas canvas, Size size) {
    const paperColor = Color(0xFFFAF8F5); // Must match paper roll bg
    const toothWidth = 8.0;
    const toothHeight = 8.0;

    final path = Path();

    if (isTop) {
      // Zigzag at top: flat bottom, jagged top edge
      path.moveTo(0, size.height);
      path.lineTo(0, toothHeight);

      var x = 0.0;
      while (x < size.width) {
        path.lineTo(x + toothWidth / 2, 0);
        path.lineTo(x + toothWidth, toothHeight);
        x += toothWidth;
      }

      path.lineTo(size.width, size.height);
      path.close();
    } else {
      // Zigzag at bottom: flat top, jagged bottom edge
      path.moveTo(0, 0);
      path.lineTo(size.width, 0);
      path.lineTo(size.width, size.height - toothHeight);

      var x = size.width;
      while (x > 0) {
        path.lineTo(x - toothWidth / 2, size.height);
        path.lineTo(x - toothWidth, size.height - toothHeight);
        x -= toothWidth;
      }

      path.lineTo(0, 0);
      path.close();
    }

    // Fill the paper-colored shape
    canvas.drawPath(
      path,
      Paint()
        ..color = paperColor
        ..style = PaintingStyle.fill,
    );

    // Subtle shadow along the torn edge
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5,
    );
  }

  @override
  bool shouldRepaint(_ZigzagEdgePainter oldDelegate) =>
      isTop != oldDelegate.isTop;
}
