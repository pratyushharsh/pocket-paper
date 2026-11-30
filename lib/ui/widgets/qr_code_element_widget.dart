import 'package:flutter/material.dart';

import '../../models/print_elements.dart';
import '../painters/qr_code_painter.dart';

// ─────────────────────────────────────────────────────────────────────────────
// QrCodeElementWidget — Renders a QR code on the paper roll using CustomPaint.
// The size is determined by the module size from the ESC/POS command.
// ─────────────────────────────────────────────────────────────────────────────

class QrCodeElementWidget extends StatelessWidget {
  final QrCodeElement element;

  const QrCodeElementWidget({super.key, required this.element});

  @override
  Widget build(BuildContext context) {
    // QR module size * estimated module count gives us the rendered size.
    // A typical QR code is ~21-177 modules. We calculate a reasonable size.
    final size = (element.moduleSize * 33).toDouble().clamp(80.0, 300.0);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Container(
          width: size,
          height: size,
          padding: const EdgeInsets.all(8),
          color: Colors.white,
          child: CustomPaint(
            size: Size(size - 16, size - 16),
            painter: QrCodePainter(element: element),
          ),
        ),
      ),
    );
  }
}
