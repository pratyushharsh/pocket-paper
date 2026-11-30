import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import '../../models/print_elements.dart';

// ─────────────────────────────────────────────────────────────────────────────
// QrCodePainter — CustomPainter that renders QR codes using the `qr` package.
// Creates a QrCode → QrImage, then paints each dark module as a filled square.
// ─────────────────────────────────────────────────────────────────────────────

class QrCodePainter extends CustomPainter {
  final QrCodeElement element;

  QrCodePainter({required this.element});

  @override
  void paint(Canvas canvas, Size size) {
    try {
      final errorCorrection = _mapErrorCorrection(element.errorCorrection);
      final qrCode = QrCode.fromData(
        data: element.data,
        errorCorrectLevel: errorCorrection,
      );
      final qrImage = QrImage(qrCode);

      final moduleCount = qrImage.moduleCount;
      final moduleSize = size.width / moduleCount;

      final darkPaint = Paint()
        ..color = Colors.black
        ..style = PaintingStyle.fill;

      for (var row = 0; row < moduleCount; row++) {
        for (var col = 0; col < moduleCount; col++) {
          if (qrImage.isDark(row, col)) {
            canvas.drawRect(
              Rect.fromLTWH(
                col * moduleSize,
                row * moduleSize,
                moduleSize,
                moduleSize,
              ),
              darkPaint,
            );
          }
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
        text: 'QR: ${element.data}',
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

  int _mapErrorCorrection(QrErrorCorrection ec) {
    return switch (ec) {
      QrErrorCorrection.low => QrErrorCorrectLevel.L,
      QrErrorCorrection.medium => QrErrorCorrectLevel.M,
      QrErrorCorrection.quartile => QrErrorCorrectLevel.Q,
      QrErrorCorrection.high => QrErrorCorrectLevel.H,
    };
  }

  @override
  bool shouldRepaint(QrCodePainter oldDelegate) =>
      element.data != oldDelegate.element.data ||
      element.moduleSize != oldDelegate.element.moduleSize;
}
