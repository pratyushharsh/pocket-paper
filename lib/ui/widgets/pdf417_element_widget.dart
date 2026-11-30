import 'package:barcode/barcode.dart' as bc;
import 'package:flutter/material.dart';

import '../../models/print_elements.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Pdf417ElementWidget — Renders a PDF417 2D barcode on the paper roll using
// the `barcode` package's built-in PDF417 encoder + CustomPaint renderer.
// ─────────────────────────────────────────────────────────────────────────────

class Pdf417ElementWidget extends StatelessWidget {
  final Pdf417Element element;

  const Pdf417ElementWidget({super.key, required this.element});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: CustomPaint(
          size: const Size(380, 120),
          painter: _Pdf417Painter(element: element),
        ),
      ),
    );
  }
}

class _Pdf417Painter extends CustomPainter {
  final Pdf417Element element;

  const _Pdf417Painter({required this.element});

  @override
  void paint(Canvas canvas, Size size) {
    try {
      final barcode = bc.Barcode.pdf417();
      final data = barcode.make(
        element.data,
        width: size.width,
        height: size.height,
      );

      final paint = Paint()
        ..color = Colors.black
        ..style = PaintingStyle.fill;

      final bgPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill;

      // Draw white background
      canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

      // Draw each bar element
      for (final elem in data) {
        if (elem is bc.BarcodeBar && elem.black) {
          canvas.drawRect(
            Rect.fromLTWH(elem.left, elem.top, elem.width, elem.height),
            paint,
          );
        }
      }
    } catch (e) {
      // If encoding fails (invalid data), show error
      final textPainter = TextPainter(
        text: TextSpan(
          text: 'PDF417: ${element.data}',
          style: const TextStyle(
            fontSize: 10,
            color: Colors.red,
            fontFamily: 'monospace',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width);
      textPainter.paint(canvas, Offset.zero);
    }
  }

  @override
  bool shouldRepaint(_Pdf417Painter oldDelegate) =>
      element.data != oldDelegate.element.data;
}
