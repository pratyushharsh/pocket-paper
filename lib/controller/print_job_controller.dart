import 'package:flutter/foundation.dart';

import '../models/print_elements.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PrintJobController — Central state manager that bridges the network server
// and the UI. Accumulates decoded PrintElements and raw bytes for display.
// ─────────────────────────────────────────────────────────────────────────────

class PrintJobController extends ChangeNotifier {
  /// All decoded print elements — the full receipt content.
  final List<PrintElement> _elements = [];
  List<PrintElement> get elements => List.unmodifiable(_elements);

  /// Raw received bytes — for the hex debug overlay.
  final List<int> _rawBytes = [];
  List<int> get rawBytes => List.unmodifiable(_rawBytes);

  /// Whether the hex debug overlay is visible.
  bool _showHexDebug = false;
  bool get showHexDebug => _showHexDebug;

  /// Total number of elements on the paper roll.
  int get elementCount => _elements.length;

  /// Total bytes received.
  int get totalBytesReceived => _rawBytes.length;

  /// Append new decoded elements to the paper roll.
  /// Handles merging consecutive same-width images that arrive across
  /// separate TCP packets (the decoder merges within a single packet,
  /// but strips can span multiple packets).
  void addElements(List<PrintElement> elements) {
    if (elements.isNotEmpty &&
        _elements.isNotEmpty &&
        _elements.last is ImageElement &&
        elements.first is ImageElement) {
      final prev = _elements.last as ImageElement;
      final next = elements.first as ImageElement;
      if (prev.widthPx == next.widthPx) {
        // Merge across packet boundary
        final totalHeight = prev.heightPx + next.heightPx;
        final widthBytes = (prev.widthPx + 7) ~/ 8;
        final merged = Uint8List(widthBytes * totalHeight);
        merged.setRange(0, prev.monoPixels.length, prev.monoPixels);
        merged.setRange(
          prev.monoPixels.length,
          prev.monoPixels.length + next.monoPixels.length,
          next.monoPixels,
        );
        _elements[_elements.length - 1] = ImageElement(
          widthPx: prev.widthPx,
          heightPx: totalHeight,
          monoPixels: merged,
        );
        // Add the rest (skip the first which was merged)
        _elements.addAll(elements.skip(1));
        notifyListeners();
        return;
      }
    }
    _elements.addAll(elements);
    notifyListeners();
  }

  /// Append raw bytes (for debug view).
  void addRawBytes(List<int> bytes) {
    _rawBytes.addAll(bytes);
    // Only notify if hex debug is visible to avoid unnecessary rebuilds
    if (_showHexDebug) {
      notifyListeners();
    }
  }

  /// Toggle the hex debug overlay.
  void toggleHexDebug() {
    _showHexDebug = !_showHexDebug;
    notifyListeners();
  }

  /// Clear all print data — wipes the paper roll and raw bytes.
  void clear() {
    _elements.clear();
    _rawBytes.clear();
    notifyListeners();
  }
}
