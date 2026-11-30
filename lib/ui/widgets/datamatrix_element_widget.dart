import 'package:barcode/barcode.dart' as bc;
import 'package:flutter/material.dart';

import '../../models/print_elements.dart';

// ─────────────────────────────────────────────────────────────────────────────
// DataMatrixElementWidget — Renders a DataMatrix 2D barcode on the paper
// roll using the `barcode` package's built-in DataMatrix encoder.
// ─────────────────────────────────────────────────────────────────────────────

class DataMatrixElementWidget extends StatelessWidget {
  final DataMatrixElement element;

  const DataMatrixElementWidget({super.key, required this.element});

  @override
  Widget build(BuildContext context) {
    // DataMatrix is always square-ish, size based on module size
    final displaySize = element.moduleSize * 30.0;
    final clampedSize = displaySize.clamp(80.0, 300.0);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: CustomPaint(
          size: Size(clampedSize, clampedSize),
          painter: _DataMatrixPainter(element: element),
        ),
      ),
    );
  }
}

class _DataMatrixPainter extends CustomPainter {
  final DataMatrixElement element;

  const _DataMatrixPainter({required this.element});

  @override
  void paint(Canvas canvas, Size size) {
    try {
      final barcode = bc.Barcode.dataMatrix();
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

      // Draw each module
      for (final elem in data) {
        if (elem is bc.BarcodeBar && elem.black) {
          canvas.drawRect(
            Rect.fromLTWH(elem.left, elem.top, elem.width, elem.height),
            paint,
          );
        }
      }
    } catch (e) {
      // If encoding fails, show error text
      final textPainter = TextPainter(
        text: TextSpan(
          text: 'DataMatrix: ${element.data}',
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
  bool shouldRepaint(_DataMatrixPainter oldDelegate) =>
      element.data != oldDelegate.element.data;
}
