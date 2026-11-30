import 'package:barcode/barcode.dart' as bc;
import 'package:flutter/material.dart';

import '../../models/print_elements.dart';

// ─────────────────────────────────────────────────────────────────────────────
// BarcodePainter — CustomPainter that renders 1D barcodes using the
// `barcode` package to generate bar patterns, then paints them as rects.
// ─────────────────────────────────────────────────────────────────────────────

class BarcodePainter extends CustomPainter {
  final BarcodeElement element;

  BarcodePainter({required this.element});

  @override
  void paint(Canvas canvas, Size size) {
    final barcodeType = _mapBarcodeType(element.type);
    if (barcodeType == null) {
      _paintPlaceholder(canvas, size);
      return;
    }

    try {
      final barcode = bc.Barcode.fromType(barcodeType);
      final result = barcode.make(
        element.printableData,
        width: size.width,
        height: size.height,
      );

      final paint = Paint()
        ..color = Colors.black
        ..style = PaintingStyle.fill;

      // Draw each bar element
      for (final elem in result) {
        if (elem is bc.BarcodeBar && elem.black) {
          canvas.drawRect(
            Rect.fromLTWH(elem.left, elem.top, elem.width, elem.height),
            paint,
          );
        }
      }
    } catch (e) {
      _paintPlaceholder(canvas, size);
    }
  }

  void _paintPlaceholder(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.grey.shade400
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), paint);

    final textPainter = TextPainter(
      text: TextSpan(
        text: 'BARCODE: ${element.printableData}',
        style: TextStyle(color: Colors.grey.shade600, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width);
    textPainter.paint(
      canvas,
      Offset(
        (size.width - textPainter.width) / 2,
        (size.height - textPainter.height) / 2,
      ),
    );
  }

  bc.BarcodeType? _mapBarcodeType(BarcodeType type) {
    return switch (type) {
      BarcodeType.upca => bc.BarcodeType.CodeUPCA,
      BarcodeType.upce => bc.BarcodeType.CodeUPCE,
      BarcodeType.ean13 => bc.BarcodeType.CodeEAN13,
      BarcodeType.ean8 => bc.BarcodeType.CodeEAN8,
      BarcodeType.code39 => bc.BarcodeType.Code39,
      BarcodeType.itf => bc.BarcodeType.Itf,
      BarcodeType.codabar => bc.BarcodeType.Codabar,
      BarcodeType.code93 => bc.BarcodeType.Code93,
      BarcodeType.code128 => bc.BarcodeType.Code128,
    };
  }

  @override
  bool shouldRepaint(BarcodePainter oldDelegate) =>
      element.data != oldDelegate.element.data ||
      element.type != oldDelegate.element.type;
}
