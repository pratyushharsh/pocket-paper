import 'dart:typed_data';
import 'dart:ui' show TextAlign;

// ─────────────────────────────────────────────────────────────────────────────
// PrintElement — Sealed class hierarchy representing every visual element
// that can appear on the virtual receipt paper roll.
// ─────────────────────────────────────────────────────────────────────────────

/// Base class for all decoded print output elements.
sealed class PrintElement {
  const PrintElement();
}

/// A line of text with full formatting metadata.
class TextElement extends PrintElement {
  final String text;
  final TextAlign alignment;
  final bool bold;
  final bool underline;
  final int widthMultiplier; // 1–8 (ESC/POS supports up to 8x)
  final int heightMultiplier; // 1–8
  final bool fontB; // true = smaller font
  final bool reverse; // true = white text on black background (GS B)
  final bool upsideDown; // true = 180° rotation (ESC {)
  final int charSpacing; // extra right-side spacing in dots (ESC SP)
  final bool rotated90; // true = 90° clockwise rotation (ESC V)
  final int printColor; // 0 = black, 1 = red (ESC r)
  final Map<int, Uint8List>? userChars; // custom bitmaps (char code -> bitmap)

  const TextElement({
    required this.text,
    this.alignment = TextAlign.left,
    this.bold = false,
    this.underline = false,
    this.widthMultiplier = 1,
    this.heightMultiplier = 1,
    this.fontB = false,
    this.reverse = false,
    this.upsideDown = false,
    this.charSpacing = 0,
    this.rotated90 = false,
    this.printColor = 0,
    this.userChars,
  });

  @override
  String toString() =>
      'TextElement("$text", bold=$bold, underline=$underline, '
      'align=$alignment, w=${widthMultiplier}x, h=${heightMultiplier}x, '
      'reverse=$reverse, upsideDown=$upsideDown)';
}

/// A raster (monochrome bitmap) image decoded from ESC/POS bit-image data.
class ImageElement extends PrintElement {
  final int widthPx;
  final int heightPx;

  /// Raw monochrome pixel data — 1 bit per pixel, packed MSB-first.
  /// Total bytes = ceil(widthPx / 8) * heightPx.
  final Uint8List monoPixels;

  const ImageElement({
    required this.widthPx,
    required this.heightPx,
    required this.monoPixels,
  });

  @override
  String toString() => 'ImageElement(${widthPx}x$heightPx)';
}

/// Supported 1D barcode symbologies.
enum BarcodeType {
  upca,
  upce,
  ean13,
  ean8,
  code39,
  itf,
  codabar,
  code93,
  code128,
}

/// Position of Human Readable Interpretation text for barcodes.
enum HriPosition {
  none, // 0
  above, // 1
  below, // 2
  both, // 3
}

/// A 1D barcode element with its symbology and payload.
class BarcodeElement extends PrintElement {
  final BarcodeType type;
  final String data;
  final int height; // in dots
  final int moduleWidth; // module width (1–6)
  final HriPosition hriPosition;

  const BarcodeElement({
    required this.type,
    required this.data,
    this.height = 162,
    this.moduleWidth = 3,
    this.hriPosition = HriPosition.none,
  });

  /// The payload as a reader would scan it and as the HRI line prints it.
  ///
  /// CODE128 data arrives with ESC/POS control pairs: `{A`, `{B` and `{C`
  /// select a code set, `{{` is a literal brace, `{S` and `{1`..`{4` are
  /// shift and function codes. In code set C every byte is a number 0-99
  /// that stands for two digits. None of the control pairs are printed.
  String get printableData {
    if (type != BarcodeType.code128) return data;

    final out = StringBuffer();
    var codeSetC = false;
    for (var i = 0; i < data.length; i++) {
      final unit = data.codeUnitAt(i);
      if (unit == 0x7B && i + 1 < data.length) {
        final next = data[i + 1];
        i++;
        switch (next) {
          case 'A' || 'B':
            codeSetC = false;
          case 'C':
            codeSetC = true;
          case '{':
            out.write('{');
        }
        continue;
      }
      if (codeSetC) {
        out.write(unit.toString().padLeft(2, '0'));
      } else {
        out.writeCharCode(unit);
      }
    }
    return out.toString();
  }

  @override
  String toString() => 'BarcodeElement($type, "$data")';
}

/// QR code error correction levels.
enum QrErrorCorrection {
  low, // L — ~7%
  medium, // M — ~15%
  quartile, // Q — ~25%
  high, // H — ~30%
}

/// A QR code element with payload and rendering parameters.
class QrCodeElement extends PrintElement {
  final String data;
  final int moduleSize; // dot size per module (1–16)
  final QrErrorCorrection errorCorrection;

  const QrCodeElement({
    required this.data,
    this.moduleSize = 4,
    this.errorCorrection = QrErrorCorrection.medium,
  });

  @override
  String toString() =>
      'QrCodeElement("$data", module=$moduleSize, ec=$errorCorrection)';
}

/// Vertical whitespace — represents one or more blank line feeds.
/// If [dotHeight] is non-null, the feed is measured in dots rather than lines
/// (used by ESC 3 n / ESC J n for sub-line-height spacing).
class FeedElement extends PrintElement {
  final int lines;
  final int? dotHeight;

  const FeedElement({this.lines = 1, this.dotHeight});

  @override
  String toString() => dotHeight != null
      ? 'FeedElement($dotHeight dots)'
      : 'FeedElement($lines lines)';
}

/// Paper cut marker — full or partial.
class CutElement extends PrintElement {
  final bool partial;

  const CutElement({this.partial = false});

  @override
  String toString() => 'CutElement(partial=$partial)';
}

/// Raw bytes container — used by the hex debug overlay.
class RawBytesElement extends PrintElement {
  final Uint8List bytes;

  const RawBytesElement({required this.bytes});

  @override
  String toString() => 'RawBytesElement(${bytes.length} bytes)';
}

/// Connection event banner — shows when a client connects or disconnects.
class ConnectionBannerElement extends PrintElement {
  final String clientAddress;
  final DateTime timestamp;
  final bool isConnect; // true = connected, false = disconnected

  const ConnectionBannerElement({
    required this.clientAddress,
    required this.timestamp,
    required this.isConnect,
  });

  @override
  String toString() =>
      'ConnectionBannerElement($clientAddress, ${isConnect ? "connected" : "disconnected"})';
}

/// A PDF417 2D barcode element.
class Pdf417Element extends PrintElement {
  final String data;
  final int columns; // Number of data columns (1–30, 0 = auto)
  final int securityLevel; // Error correction level (0–8)
  final int rowHeight; // Module height in dots
  final int moduleWidth; // Module width in dots

  const Pdf417Element({
    required this.data,
    this.columns = 0,
    this.securityLevel = 1,
    this.rowHeight = 3,
    this.moduleWidth = 3,
  });

  @override
  String toString() =>
      'Pdf417Element("$data", cols=$columns, sec=$securityLevel)';
}

/// A DataMatrix 2D barcode element.
class DataMatrixElement extends PrintElement {
  final String data;
  final int moduleSize;

  const DataMatrixElement({required this.data, this.moduleSize = 4});

  @override
  String toString() => 'DataMatrixElement("$data", module=$moduleSize)';
}
