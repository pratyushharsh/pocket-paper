import 'package:flutter/material.dart';

import '../../models/print_elements.dart';
import '../painters/barcode_painter.dart';

// ─────────────────────────────────────────────────────────────────────────────
// BarcodeElementWidget — Renders a 1D barcode on the paper roll using
// CustomPaint with the BarcodePainter, plus optional HRI text.
// ─────────────────────────────────────────────────────────────────────────────

class BarcodeElementWidget extends StatelessWidget {
  final BarcodeElement element;

  const BarcodeElementWidget({super.key, required this.element});

  @override
  Widget build(BuildContext context) {
    final barcodeHeight = element.height.toDouble().clamp(40.0, 300.0);
    final barcodeWidth =
        element.printableData.length * element.moduleWidth * 2.0 + 40;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // HRI text above
            if (element.hriPosition == HriPosition.above ||
                element.hriPosition == HriPosition.both)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  element.printableData,
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color: Colors.black87,
                  ),
                ),
              ),

            // Barcode
            Container(
              width: barcodeWidth.clamp(100.0, 380.0),
              height: barcodeHeight,
              color: Colors.white,
              child: CustomPaint(
                size: Size(barcodeWidth.clamp(100.0, 380.0), barcodeHeight),
                painter: BarcodePainter(element: element),
              ),
            ),

            // HRI text below
            if (element.hriPosition == HriPosition.below ||
                element.hriPosition == HriPosition.both)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  element.printableData,
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color: Colors.black87,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
