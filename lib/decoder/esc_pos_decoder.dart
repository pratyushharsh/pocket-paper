import 'dart:ui' show TextAlign;

import 'package:flutter/foundation.dart';

import '../models/print_elements.dart';
import '../utils/byte_utils.dart';
import 'codepage.dart';
import 'esc_pos_commands.dart';
import 'print_decoder.dart';

// ─────────────────────────────────────────────────────────────────────────────
// EscPosDecoder — Full ESC/POS protocol decoder implementing a byte-level
// state machine. Processes raw TCP byte streams and emits PrintElements.
//
// This handles:
//  • Text with formatting (bold, underline, alignment, size, reverse,
//    upside-down, 90° rotation, character spacing, print color)
//  • Raster bit images (GS v 0)
//  • Column bit images (ESC *)
//  • 1D barcodes (GS k)
//  • QR codes (GS ( k)
//  • PDF417 barcodes (GS ( k, cn=48)
//  • DataMatrix codes (GS ( k, cn=54)
//  • Line feeds, paper cuts, initialization
//  • Line spacing control (ESC 2, ESC 3)
//  • Print position (ESC $, ESC \, ESC D)
//  • Code page switching
//  • Downloaded/NV graphics storage and recall
//  • Partial command buffering (TCP chunks may split a command mid-byte)
// ─────────────────────────────────────────────────────────────────────────────

class EscPosDecoder extends PrintDecoder {
  @override
  String get name => 'ESC/POS';

  // ─── Internal byte buffer (accumulates TCP chunks) ──────────────────────
  final List<int> _buffer = [];

  // ─── Current formatting state ───────────────────────────────────────────
  bool _bold = false;
  bool _underline = false;
  TextAlign _alignment = TextAlign.left;
  int _widthMultiplier = 1;
  int _heightMultiplier = 1;
  bool _fontB = false;
  bool _reverse = false;
  bool _upsideDown = false;
  int _charSpacing = 0;
  bool _rotated90 = false;
  int _printColor = 0; // 0 = black, 1 = red

  // ─── Line spacing state ─────────────────────────────────────────────────
  // 0 = use default line spacing (~30 dots); >0 = custom dot-level spacing.
  int _lineSpacingDots = 0;

  // ─── Horizontal tab stop positions (in column units) ────────────────────
  List<int> _tabStops = [];

  // ─── Barcode configuration state ────────────────────────────────────────
  int _barcodeHeight = 162;
  int _barcodeWidth = 3;
  HriPosition _hriPosition = HriPosition.none;

  // ─── QR code accumulation state ─────────────────────────────────────────
  int _qrModuleSize = 4;
  QrErrorCorrection _qrErrorCorrection = QrErrorCorrection.medium;
  String _qrData = '';

  // ─── PDF417 accumulation state ──────────────────────────────────────────
  int _pdf417Columns = 0;
  int _pdf417SecurityLevel = 1;
  int _pdf417RowHeight = 3;
  int _pdf417ModuleWidth = 3;
  String _pdf417Data = '';

  // ─── DataMatrix accumulation state ──────────────────────────────────────
  int _dataMatrixModuleSize = 4;
  String _dataMatrixData = '';

  // ─── Downloaded graphics store ──────────────────────────────────────────
  final Map<int, ImageElement> _downloadedGraphics = {};
  final Map<int, ImageElement> _nvGraphics = {};

  // ─── User-defined character set (ESC &) ─────────────────────────────────
  // Map of char code (32-126) to 1bpp bitmap data.
  final Map<int, Uint8List> _userChars = {};
  bool _userCharsActive = false;

  // ─── Text accumulator for the current line ──────────────────────────────
  final List<int> _textBytes = [];

  // ─── Code page decoder ─────────────────────────────────────────────────
  final CodePageDecoder _codepage = CodePageDecoder();

  // Track if the last emitted element was a raster image — used to skip
  // redundant LFs that follow GS v 0 (the image already advances the paper).
  bool _lastWasRasterImage = false;

  /// Optional callback to write response bytes back to the POS client.
  /// Used for status queries (DLE EOT, GS r, etc.).
  final void Function(List<int> bytes)? responseWriter;

  EscPosDecoder({this.responseWriter});

  @override
  void reset() {
    _buffer.clear();
    _resetFormatting();
  }

  /// Resets formatting state without clearing the byte buffer.
  /// Used internally when processing ESC @ (initialize) during a decode pass.
  void _resetFormatting() {
    _textBytes.clear();
    _bold = false;
    _underline = false;
    _alignment = TextAlign.left;
    _widthMultiplier = 1;
    _heightMultiplier = 1;
    _fontB = false;
    _reverse = false;
    _upsideDown = false;
    _charSpacing = 0;
    _rotated90 = false;
    _printColor = 0;
    _lineSpacingDots = 0;
    _tabStops = [];
    _barcodeHeight = 162;
    _barcodeWidth = 3;
    _hriPosition = HriPosition.none;
    _qrModuleSize = 4;
    _qrErrorCorrection = QrErrorCorrection.medium;
    _qrData = '';
    _pdf417Columns = 0;
    _pdf417SecurityLevel = 1;
    _pdf417RowHeight = 3;
    _pdf417ModuleWidth = 3;
    _pdf417Data = '';
    _dataMatrixModuleSize = 4;
    _dataMatrixData = '';
    _downloadedGraphics.clear();
    _userCharsActive = false;
    _userChars.clear();
    _codepage.reset();
    _lastWasRasterImage = false;
  }

  @override
  List<PrintElement> decode(Uint8List data) {
    _buffer.addAll(data);
    final elements = <PrintElement>[];
    var pos = 0;

    while (pos < _buffer.length) {
      final byte = _buffer[pos];

      // ─── LF: Flush text line ────────────────────────────────────────
      // On a real thermal printer, LF = "print buffered text + advance
      // one line." The TextElement height provides the line advance, so
      // we only emit FeedElement for blank lines (no text to flush).
      // After a raster image (GS v 0), LF is redundant — the image
      // already advanced the paper, so we skip it.
      if (byte == kLF) {
        if (_lastWasRasterImage) {
          // Skip LF after raster image — already advanced by GS v 0
          _lastWasRasterImage = false;
          pos++;
          continue;
        }
        final hadText = _textBytes.isNotEmpty;
        _flushText(elements);
        if (!hadText) {
          if (_lineSpacingDots > 0) {
            elements.add(FeedElement(lines: 1, dotHeight: _lineSpacingDots));
          } else {
            elements.add(const FeedElement(lines: 1));
          }
        }
        pos++;
        continue;
      }

      // Any non-LF byte clears the raster-image flag
      if (byte != kLF) {
        _lastWasRasterImage = false;
      }

      // ─── CR: Ignore (Windows-style line endings) ──────────────────────
      if (byte == kCR) {
        pos++;
        continue;
      }

      // ─── HT: Tab → emit spaces to next tab stop ─────────────────────
      if (byte == kHT) {
        if (_tabStops.isNotEmpty) {
          // Find the next tab stop after current text position
          final currentCol = _textBytes.length;
          int spacesToAdd = 4; // fallback
          for (final stop in _tabStops) {
            if (stop > currentCol) {
              spacesToAdd = stop - currentCol;
              break;
            }
          }
          _textBytes.addAll(List.filled(spacesToAdd, 0x20));
        } else {
          _textBytes.addAll([0x20, 0x20, 0x20, 0x20]); // Default 4-space tab
        }
        pos++;
        continue;
      }

      // ─── ESC (0x1B): Process ESC command ──────────────────────────────
      if (byte == kESC) {
        final result = _processEscCommand(pos, elements);
        if (result == -1) {
          // Not enough bytes to complete the command — wait for more data
          break;
        }
        pos = result;
        continue;
      }

      // ─── DLE (0x10): Real-time commands ────────────────────────────
      if (byte == kDLE) {
        final result = _processDleCommand(pos, elements);
        if (result == -1) break;
        pos = result;
        continue;
      }

      // ─── FS (0x1C): File Separator commands ─────────────────────────
      if (byte == 0x1C) {
        final result = _processFsCommand(pos, elements);
        if (result == -1) break;
        pos = result;
        continue;
      }

      // ─── GS (0x1D): Process GS command ────────────────────────────────
      if (byte == kGS) {
        final result = _processGsCommand(pos, elements);
        if (result == -1) {
          break;
        }
        pos = result;
        continue;
      }

      // ─── Printable byte (0x20–0xFF) → accumulate text ──────────────
      if (byte >= 0x20) {
        _textBytes.add(byte);
        pos++;
        continue;
      }

      // ─── Unknown control character → skip ──────────────────────────
      pos++;
    }

    // Trim consumed bytes from buffer
    if (pos > 0 && pos <= _buffer.length) {
      _buffer.removeRange(0, pos);
    }

    // ─── Merge consecutive same-width raster images ──────────────────
    // POS systems often send large images as horizontal strips (e.g. 24
    // rows per GS v 0). We stitch them into a single ImageElement to
    // avoid visible gaps between strips in the UI.
    return _mergeConsecutiveImages(elements);
  }

  /// Merges adjacent ImageElements with identical widths into one.
  /// Also absorbs FeedElements between consecutive same-width images,
  /// since those are artifacts of the strip-based sending pattern.
  List<PrintElement> _mergeConsecutiveImages(List<PrintElement> elements) {
    if (elements.length < 2) return elements;

    final result = <PrintElement>[];
    int i = 0;

    while (i < elements.length) {
      final current = elements[i];

      if (current is! ImageElement) {
        result.add(current);
        i++;
        continue;
      }

      // Collect consecutive images with the same width,
      // skipping over FeedElements between them
      final strips = <ImageElement>[current];
      int j = i + 1;
      while (j < elements.length) {
        if (elements[j] is ImageElement &&
            (elements[j] as ImageElement).widthPx == current.widthPx) {
          strips.add(elements[j] as ImageElement);
          j++;
        } else if (elements[j] is FeedElement &&
            j + 1 < elements.length &&
            elements[j + 1] is ImageElement &&
            (elements[j + 1] as ImageElement).widthPx == current.widthPx) {
          // Skip the FeedElement between two same-width images
          j++;
        } else {
          break;
        }
      }

      if (strips.length == 1) {
        result.add(current);
      } else {
        // Merge all strips into a single image
        final totalHeight = strips.fold<int>(
          0,
          (sum, img) => sum + img.heightPx,
        );
        final widthBytes = (current.widthPx + 7) ~/ 8;

        final merged = Uint8List(widthBytes * totalHeight);
        var offset = 0;
        for (final strip in strips) {
          merged.setRange(
            offset,
            offset + strip.monoPixels.length,
            strip.monoPixels,
          );
          offset += strip.monoPixels.length;
        }

        result.add(
          ImageElement(
            widthPx: current.widthPx,
            heightPx: totalHeight,
            monoPixels: merged,
          ),
        );
      }

      i = j;
    }

    return result;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ESC Command Processor
  // ═══════════════════════════════════════════════════════════════════════════

  /// Processes an ESC command starting at [pos].
  /// Returns the new position after the command, or -1 if incomplete.
  int _processEscCommand(int pos, List<PrintElement> elements) {
    if (pos + 1 >= _buffer.length) return -1; // Need at least ESC + cmd

    final cmd = _buffer[pos + 1];

    switch (cmd) {
      // ─── ESC @ — Initialize (reset) ────────────────────────────────────
      case kEscInit:
        _flushText(elements);
        _resetFormatting();
        return pos + 2;

      // ─── ESC ! n — Select print mode bitmask ──────────────────────────
      case kEscPrintMode:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        final n = _buffer[pos + 2];
        _fontB = (n & 0x01) != 0; // Bit 0
        _bold = (n & 0x08) != 0; // Bit 3
        _heightMultiplier = (n & 0x10) != 0 ? 2 : 1; // Bit 4
        _widthMultiplier = (n & 0x20) != 0 ? 2 : 1; // Bit 5
        _underline = (n & 0x80) != 0; // Bit 7
        return pos + 3;

      // ─── ESC E n — Bold on/off ────────────────────────────────────────
      case kEscBold:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        _bold = (_buffer[pos + 2] & 0x01) != 0;
        return pos + 3;

      // ─── ESC - n — Underline on/off ───────────────────────────────────
      case kEscUnderline:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        _underline = _buffer[pos + 2] != 0 && _buffer[pos + 2] != 48;
        return pos + 3;

      // ─── ESC a n — Alignment ──────────────────────────────────────────
      case kEscAlign:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        final n = _buffer[pos + 2];
        _alignment = switch (n) {
          0 || 48 => TextAlign.left,
          1 || 49 => TextAlign.center,
          2 || 50 => TextAlign.right,
          _ => TextAlign.left,
        };
        return pos + 3;

      // ─── ESC d n — Feed n lines ───────────────────────────────────────
      case kEscFeedLines:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        elements.add(FeedElement(lines: _buffer[pos + 2]));
        return pos + 3;

      // ─── ESC J n — Feed n dots ─────────────────────────────────────────
      case kEscFeedDots:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        elements.add(FeedElement(lines: 1, dotHeight: _buffer[pos + 2]));
        return pos + 3;

      // ─── ESC 2 — Select default line spacing ──────────────────────────
      case kEscDefaultSpacing:
        _lineSpacingDots = 0;
        return pos + 2;

      // ─── ESC 3 n — Set line spacing to n dots ─────────────────────────
      case kEscCustomSpacing:
        if (pos + 2 >= _buffer.length) return -1;
        _lineSpacingDots = _buffer[pos + 2];
        return pos + 3;

      // ─── ESC SP n — Set right-side character spacing ──────────────────
      case kEscCharSpacing:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        _charSpacing = _buffer[pos + 2];
        return pos + 3;

      // ─── ESC { n — Upside-down mode on/off ────────────────────────────
      case kEscUpsideDown:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        _upsideDown = (_buffer[pos + 2] & 0x01) != 0;
        return pos + 3;

      // ─── ESC V n — 90° clockwise rotation on/off ─────────────────────
      case kEscRotate90:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        _rotated90 = (_buffer[pos + 2] & 0x01) != 0;
        return pos + 3;

      // ─── ESC r n — Select print color ─────────────────────────────────
      case kEscColor:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        _printColor = _buffer[pos + 2] & 0x01;
        return pos + 3;

      // ─── ESC $ nL nH — Set absolute print position ────────────────────
      case kEscAbsolutePos:
        if (pos + 3 >= _buffer.length) return -1;
        // We store this but it primarily affects columnar layouts.
        // For the virtual printer, we approximate with leading spaces.
        return pos + 4;

      // ─── ESC \ nL nH — Set relative print position ────────────────────
      case kEscRelativePos:
        if (pos + 3 >= _buffer.length) return -1;
        return pos + 4;

      // ─── ESC D [n1…nk] NUL — Set horizontal tab positions ─────────────
      case kEscSetTabStops:
        return _processSetTabStops(pos);

      // ─── ESC * m nL nH [data] — Column bit-image ──────────────────────
      case kEscBitImage:
        return _processColumnBitImage(pos, elements);

      // ─── ESC t n — Select code page ───────────────────────────────────
      case kEscCodePage:
        if (pos + 2 >= _buffer.length) return -1;
        _codepage.setCodePage(_buffer[pos + 2]);
        return pos + 3;

      // ─── ESC % n — Select/cancel user-defined character set ───────────
      case kEscSelectUserChars:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        _userCharsActive = (_buffer[pos + 2] & 0x01) != 0;
        return pos + 3;

      // ─── ESC & y c1 c2 [x d1...d(y*x)]... — Define user chars ─────────
      case kEscDefineUserChars:
        return _processDefineUserChars(pos);

      // ─── ESC ? n — Cancel user-defined characters ────────────────────
      case kEscCancelUserChars:
        if (pos + 2 >= _buffer.length) return -1;
        _userChars.remove(_buffer[pos + 2]);
        return pos + 3;

      // ─── ESC M n — Select font ────────────────────────────────────────
      case kEscFont:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        _fontB = _buffer[pos + 2] == 1;
        return pos + 3;

      // ─── ESC p m t1 t2 — Cash drawer pulse (skip) ─────────────────────
      case kEscPulse:
        if (pos + 4 >= _buffer.length) return -1;
        return pos + 5;

      // ─── Unknown ESC command → skip ESC + cmd byte ────────────────────
      default:
        return pos + 2;
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // GS Command Processor
  // ═══════════════════════════════════════════════════════════════════════════

  /// Processes a GS command starting at [pos].
  /// Returns the new position after the command, or -1 if incomplete.
  int _processGsCommand(int pos, List<PrintElement> elements) {
    if (pos + 1 >= _buffer.length) return -1;

    final cmd = _buffer[pos + 1];

    switch (cmd) {
      // ─── GS ! n — Character size ──────────────────────────────────────
      case kGsCharSize:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        final n = _buffer[pos + 2];
        _heightMultiplier = (n & 0x07) + 1; // Bits 0-2
        _widthMultiplier = ((n >> 4) & 0x07) + 1; // Bits 4-6
        return pos + 3;

      // ─── GS V m — Cut paper ───────────────────────────────────────────
      case kGsCut:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        final m = _buffer[pos + 2];
        if (m == 0x41 || m == 0x42) {
          // Feed-and-cut variants require an extra byte (n = feed lines)
          if (pos + 3 >= _buffer.length) return -1;
          elements.add(CutElement(partial: m == 0x42));
          return pos + 4;
        }
        elements.add(CutElement(partial: m == 1 || m == 49));
        return pos + 3;

      // ─── GS v 0 — Raster bit image ───────────────────────────────────
      case kGsRasterImage:
        return _processRasterImage(pos, elements);

      // ─── GS k — Print barcode ─────────────────────────────────────────
      case kGsBarcode:
        return _processBarcode(pos, elements);

      // ─── GS ( k — 2D symbol (QR code, PDF417, DataMatrix) ───────────────
      case kGsSymbol2D:
        return _process2DSymbol(pos, elements);

      // ─── GS h — Set barcode height ────────────────────────────────────
      case kGsBarcodeHeight:
        if (pos + 2 >= _buffer.length) return -1;
        _barcodeHeight = _buffer[pos + 2];
        return pos + 3;

      // ─── GS w — Set barcode module width ──────────────────────────────
      case kGsBarcodeWidth:
        if (pos + 2 >= _buffer.length) return -1;
        _barcodeWidth = _buffer[pos + 2].clamp(1, 6);
        return pos + 3;

      // ─── GS H — Set HRI position ─────────────────────────────────────
      case kGsHriPosition:
        if (pos + 2 >= _buffer.length) return -1;
        final n = _buffer[pos + 2];
        _hriPosition = switch (n) {
          0 || 48 => HriPosition.none,
          1 || 49 => HriPosition.above,
          2 || 50 => HriPosition.below,
          3 || 51 => HriPosition.both,
          _ => HriPosition.none,
        };
        return pos + 3;

      // ─── GS B n — Reverse (white-on-black) mode on/off ────────────────
      case kGsReverse:
        if (pos + 2 >= _buffer.length) return -1;
        _flushText(elements);
        _reverse = (_buffer[pos + 2] & 0x01) != 0;
        return pos + 3;

      // ─── GS f n — Select HRI font ─────────────────────────────────────
      case kGsHriFont:
        if (pos + 2 >= _buffer.length) return -1;
        // Store but don't render differently — HRI uses the same font
        return pos + 3;

      // ─── GS b n — Smoothing mode on/off ────────────────────────────────
      case kGsSmoothing:
        if (pos + 2 >= _buffer.length) return -1;
        // Smoothing is a hardware hint — no visual effect in virtual printer
        return pos + 3;

      // Note: GS ( L (download graphics) shares the prefix byte 0x28 with
      // GS ( k (2D symbols). Both are dispatched via the kGsSymbol2D case
      // above, and _process2DSymbol checks the sub-command byte to tell them
      // apart.
      // ─── GS 8 L — Download graphics (large format) ─────────────────────
      case kGsDownloadGraphics8:
        return _processDownloadGraphics8(pos, elements);

      // ─── GS a n — Automatic status back (ASB) ─────────────────────────
      case kGsAsb:
        if (pos + 2 >= _buffer.length) return -1;
        _sendAsbStatus(_buffer[pos + 2]);
        return pos + 3;

      // ─── GS r n — Transmit status ──────────────────────────────────────
      case kGsTransmitStatus:
        if (pos + 2 >= _buffer.length) return -1;
        _sendStatusResponse(_buffer[pos + 2]);
        return pos + 3;

      // ─── GS I n — Transmit printer ID ──────────────────────────────────
      case kGsPrinterId:
        if (pos + 2 >= _buffer.length) return -1;
        _sendPrinterIdResponse(_buffer[pos + 2]);
        return pos + 3;

      // ─── Unknown GS command → skip GS + cmd byte ─────────────────────
      default:
        return pos + 2;
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Raster Image Decoder (GS v 0)
  // ═══════════════════════════════════════════════════════════════════════════

  /// Parses `GS v 0 m xL xH yL yH [image data]`.
  ///
  /// Standard pkt_esc_pos_utils format (cRasterImg2 = '\x1Dv0'):
  ///   [0x1D, 0x76, 0x30, m, xL, xH, yL, yH, ...data...]
  int _processRasterImage(int pos, List<PrintElement> elements) {
    // GS(1) v(1) '0'(1) m(1) xL(1) xH(1) yL(1) yH(1) = 8 bytes header
    if (pos + 7 >= _buffer.length) return -1;

    if (_buffer[pos + 2] != kGsRasterImageSub) {
      // Not GS v 0 — treat 'v' as unknown GS command, skip GS+v
      return pos + 2;
    }

    // pos+3 = m (mode: 0=normal, 1=dbl-w, 2=dbl-h, 3=both)
    final xL = _buffer[pos + 4];
    final xH = _buffer[pos + 5];
    final yL = _buffer[pos + 6];
    final yH = _buffer[pos + 7];

    final widthBytes = readUint16LE(xL, xH); // width in bytes
    final heightDots = readUint16LE(yL, yH); // height in dots
    final widthDots = widthBytes * 8;

    final totalImageBytes = widthBytes * heightDots;
    const headerSize = 8; // GS v '0' m xL xH yL yH

    if (pos + headerSize + totalImageBytes > _buffer.length) {
      return -1; // Not enough image data yet
    }

    _flushText(elements);

    final imageData = Uint8List.fromList(
      _buffer.sublist(pos + headerSize, pos + headerSize + totalImageBytes),
    );

    elements.add(
      ImageElement(
        widthPx: widthDots,
        heightPx: heightDots,
        monoPixels: imageData,
      ),
    );

    // Mark that we just emitted a raster image — the next LF should be
    // skipped since GS v 0 already advances the paper past the image.
    _lastWasRasterImage = true;

    return pos + headerSize + totalImageBytes;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Barcode Decoder (GS k)
  // ═══════════════════════════════════════════════════════════════════════════

  /// Parses `GS k m [data] NUL` (format A) or `GS k m n [data]` (format B).
  int _processBarcode(int pos, List<PrintElement> elements) {
    if (pos + 2 >= _buffer.length) return -1;

    final m = _buffer[pos + 2];

    if (m <= 6) {
      // ─── Format A: GS k m d1...dk NUL ──────────────────────────────
      // Data terminated by NUL (0x00)
      final dataStart = pos + 3;
      int nulPos = -1;
      for (var i = dataStart; i < _buffer.length; i++) {
        if (_buffer[i] == 0x00) {
          nulPos = i;
          break;
        }
      }
      if (nulPos == -1) return -1; // NUL not found yet

      _flushText(elements);
      final data = String.fromCharCodes(_buffer.sublist(dataStart, nulPos));
      elements.add(
        BarcodeElement(
          type: _mapBarcodeType(m),
          data: data,
          height: _barcodeHeight,
          moduleWidth: _barcodeWidth,
          hriPosition: _hriPosition,
        ),
      );
      return nulPos + 1;
    } else if (m >= 65 && m <= 73) {
      // ─── Format B: GS k m n d1...dn ────────────────────────────────
      if (pos + 3 >= _buffer.length) return -1;
      final n = _buffer[pos + 3]; // number of data bytes
      final dataStart = pos + 4;
      if (dataStart + n > _buffer.length) return -1;

      _flushText(elements);
      final data = String.fromCharCodes(
        _buffer.sublist(dataStart, dataStart + n),
      );
      elements.add(
        BarcodeElement(
          type: _mapBarcodeType(m),
          data: data,
          height: _barcodeHeight,
          moduleWidth: _barcodeWidth,
          hriPosition: _hriPosition,
        ),
      );
      return dataStart + n;
    }

    // Unknown barcode type — skip
    return pos + 3;
  }

  BarcodeType _mapBarcodeType(int m) {
    return switch (m) {
      0 || 65 => BarcodeType.upca,
      1 || 66 => BarcodeType.upce,
      2 || 67 => BarcodeType.ean13,
      3 || 68 => BarcodeType.ean8,
      4 || 69 => BarcodeType.code39,
      5 || 70 => BarcodeType.itf,
      6 || 71 => BarcodeType.codabar,
      72 => BarcodeType.code93,
      73 => BarcodeType.code128,
      _ => BarcodeType.code128,
    };
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 2D Symbol Decoder (GS ( k) — QR Codes, PDF417, DataMatrix
  // Also handles GS ( L — Downloaded graphics (same prefix byte 0x28)
  // ═══════════════════════════════════════════════════════════════════════════

  /// Parses `GS ( k pL pH cn fn [params]` or `GS ( L pL pH m fn [params]`.
  ///
  /// 2D symbol commands are multi-step:
  ///   1. Select model / set params (fn=65, 67, 69)
  ///   2. Store data               (fn=80)
  ///   3. Print symbol             (fn=81) → emits the element
  int _process2DSymbol(int pos, List<PrintElement> elements) {
    // Minimum: GS(1) ((1) sub(1) pL(1) pH(1) cn(1) fn(1) = 7 bytes
    if (pos + 6 >= _buffer.length) return -1;

    final subCmd = _buffer[pos + 2];

    // ─── GS ( L — Downloaded graphics ──────────────────────────────────
    if (subCmd == kGsDownloadGraphicsSub) {
      return _processDownloadGraphics(pos, elements);
    }

    if (subCmd != kGsSymbol2DSub) {
      return pos + 2; // Not GS ( k or GS ( L — unknown
    }

    final pL = _buffer[pos + 3];
    final pH = _buffer[pos + 4];
    final paramLength = readUint16LE(pL, pH); // includes cn + fn + data
    final totalLength = 5 + paramLength; // GS ( k pL pH + paramLength

    if (pos + totalLength > _buffer.length) return -1;

    final cn = _buffer[pos + 5];
    final fn = _buffer[pos + 6];

    // ─── QR Code (cn = 49) ────────────────────────────────────────────
    if (cn == kQrSymbolType) {
      switch (fn) {
        case kQrFnSelectModel:
          // fn=65: Select model — we ignore model selection (always QR Model 2)
          break;

        case kQrFnModuleSize:
          // fn=67: Set module size — 1 data byte
          if (pos + 7 < _buffer.length) {
            _qrModuleSize = _buffer[pos + 7].clamp(1, 16);
          }
          break;

        case kQrFnErrorCorrection:
          // fn=69: Set error correction — 1 data byte
          if (pos + 7 < _buffer.length) {
            _qrErrorCorrection = switch (_buffer[pos + 7]) {
              48 => QrErrorCorrection.low,
              49 => QrErrorCorrection.medium,
              50 => QrErrorCorrection.quartile,
              51 => QrErrorCorrection.high,
              _ => QrErrorCorrection.medium,
            };
          }
          break;

        case kQrFnStoreData:
          // fn=80: Store data — paramLength - 3 bytes of data (minus cn, fn, m)
          final dataLength = paramLength - 3;
          if (dataLength > 0 && pos + 8 + dataLength <= _buffer.length) {
            _qrData = String.fromCharCodes(
              _buffer.sublist(pos + 8, pos + 8 + dataLength),
            );
          }
          break;

        case kQrFnPrintSymbol:
          // fn=81: Print the QR code
          if (_qrData.isNotEmpty) {
            _flushText(elements);
            elements.add(
              QrCodeElement(
                data: _qrData,
                moduleSize: _qrModuleSize,
                errorCorrection: _qrErrorCorrection,
              ),
            );
            _qrData = '';
          }
          break;
      }
    }
    // ─── PDF417 (cn = 48) ─────────────────────────────────────────────
    else if (cn == kPdf417SymbolType) {
      switch (fn) {
        case 65: // fn=65: Set number of columns
          if (pos + 7 < _buffer.length) {
            _pdf417Columns = _buffer[pos + 7].clamp(0, 30);
          }
          break;

        case 67: // fn=67: Set module width
          if (pos + 7 < _buffer.length) {
            _pdf417ModuleWidth = _buffer[pos + 7].clamp(1, 8);
          }
          break;

        case 68: // fn=68: Set row height
          if (pos + 7 < _buffer.length) {
            _pdf417RowHeight = _buffer[pos + 7].clamp(2, 8);
          }
          break;

        case 69: // fn=69: Set error correction level
          if (pos + 7 < _buffer.length) {
            _pdf417SecurityLevel = _buffer[pos + 7].clamp(0, 8);
          }
          break;

        case 80: // fn=80: Store data
          final dataLength = paramLength - 3;
          if (dataLength > 0 && pos + 8 + dataLength <= _buffer.length) {
            _pdf417Data = String.fromCharCodes(
              _buffer.sublist(pos + 8, pos + 8 + dataLength),
            );
          }
          break;

        case 81: // fn=81: Print the PDF417
          if (_pdf417Data.isNotEmpty) {
            _flushText(elements);
            elements.add(
              Pdf417Element(
                data: _pdf417Data,
                columns: _pdf417Columns,
                securityLevel: _pdf417SecurityLevel,
                rowHeight: _pdf417RowHeight,
                moduleWidth: _pdf417ModuleWidth,
              ),
            );
            _pdf417Data = '';
          }
          break;
      }
    }
    // ─── DataMatrix (cn = 54) ─────────────────────────────────────────
    else if (cn == kDataMatrixSymbolType) {
      switch (fn) {
        case 67: // fn=67: Set module size
          if (pos + 7 < _buffer.length) {
            _dataMatrixModuleSize = _buffer[pos + 7].clamp(1, 16);
          }
          break;

        case 80: // fn=80: Store data
          final dataLength = paramLength - 3;
          if (dataLength > 0 && pos + 8 + dataLength <= _buffer.length) {
            _dataMatrixData = String.fromCharCodes(
              _buffer.sublist(pos + 8, pos + 8 + dataLength),
            );
          }
          break;

        case 81: // fn=81: Print the DataMatrix
          if (_dataMatrixData.isNotEmpty) {
            _flushText(elements);
            elements.add(
              DataMatrixElement(
                data: _dataMatrixData,
                moduleSize: _dataMatrixModuleSize,
              ),
            );
            _dataMatrixData = '';
          }
          break;
      }
    }

    return pos + totalLength;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Text Flushing
  // ═══════════════════════════════════════════════════════════════════════════

  /// Flushes the accumulated text bytes as a [TextElement] with current
  /// formatting, then clears the text buffer.
  /// ESC & y c1 c2 [x1 d1...dy*x1]...[xk d1...dy*xk]
  /// Defines characters using 1bpp vertical-byte format.
  int _processDefineUserChars(int pos) {
    if (pos + 4 >= _buffer.length) return -1;

    final y = _buffer[pos + 2]; // 1-3
    final c1 = _buffer[pos + 3]; // start code
    final c2 = _buffer[pos + 4]; // end code

    if (c1 > c2) return pos + 5; // Invalid range

    int current = pos + 5;
    for (int code = c1; code <= c2; code++) {
      if (current >= _buffer.length) return -1;
      final x = _buffer[current]; // width in dots
      final bytesNeeded = y * x;
      if (current + 1 + bytesNeeded > _buffer.length) return -1;

      final data = _buffer.sublist(current + 1, current + 1 + bytesNeeded);
      // We store the raw mapping. The widget will handle 1bpp rendering.
      _userChars[code] = Uint8List.fromList(data);

      current += 1 + bytesNeeded;
    }

    return current;
  }

  void _flushText(List<PrintElement> elements) {
    if (_textBytes.isEmpty) return;

    final text = _codepage.decodeBytes(_textBytes);
    elements.add(
      TextElement(
        text: text,
        alignment: _alignment,
        bold: _bold,
        underline: _underline,
        widthMultiplier: _widthMultiplier,
        heightMultiplier: _heightMultiplier,
        fontB: _fontB,
        reverse: _reverse,
        upsideDown: _upsideDown,
        charSpacing: _charSpacing,
        rotated90: _rotated90,
        printColor: _printColor,
        userChars: _userCharsActive ? Map.from(_userChars) : null,
      ),
    );
    _textBytes.clear();
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Tab Stop Parser
  // ═══════════════════════════════════════════════════════════════════════════

  /// Parses `ESC D [n1…nk] NUL` — sets horizontal tab stop positions.
  int _processSetTabStops(int pos) {
    // ESC D followed by up to 32 tab-stop column positions, terminated by NUL
    final dataStart = pos + 2;
    int nulPos = -1;
    for (var i = dataStart; i < _buffer.length; i++) {
      if (_buffer[i] == 0x00) {
        nulPos = i;
        break;
      }
      // Tab stops must be 1–255; a 0 terminates
      if (_buffer[i] == 0) {
        nulPos = i;
        break;
      }
    }
    if (nulPos == -1) return -1; // NUL not found yet

    if (nulPos == dataStart) {
      // ESC D NUL — clear all tab stops
      _tabStops = [];
    } else {
      _tabStops = _buffer.sublist(dataStart, nulPos).toList()..sort();
    }
    return nulPos + 1;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Column Bit-Image Decoder (ESC *)
  // ═══════════════════════════════════════════════════════════════════════════

  /// Parses `ESC * m nL nH d1...dk`.
  ///
  /// Column bit-image mode:
  ///   m=0:  8-dot single density — 1 byte per column, 8 rows
  ///   m=1:  8-dot double density — 1 byte per column, 8 rows
  ///   m=32: 24-dot single density — 3 bytes per column, 24 rows
  ///   m=33: 24-dot double density — 3 bytes per column, 24 rows
  int _processColumnBitImage(int pos, List<PrintElement> elements) {
    // ESC(1) *(1) m(1) nL(1) nH(1) = 5 bytes header minimum
    if (pos + 4 >= _buffer.length) return -1;

    final m = _buffer[pos + 2];
    final nL = _buffer[pos + 3];
    final nH = _buffer[pos + 4];
    final numColumns = readUint16LE(nL, nH);

    // Determine dots-per-column and bytes-per-column based on mode
    int dotsPerColumn;
    int bytesPerColumn;
    switch (m) {
      case 0: // 8-dot single density
      case 1: // 8-dot double density
        dotsPerColumn = 8;
        bytesPerColumn = 1;
        break;
      case 32: // 24-dot single density
      case 33: // 24-dot double density
        dotsPerColumn = 24;
        bytesPerColumn = 3;
        break;
      default:
        // Unknown mode — skip header
        return pos + 5;
    }

    final totalDataBytes = numColumns * bytesPerColumn;
    const headerSize = 5; // ESC * m nL nH

    if (pos + headerSize + totalDataBytes > _buffer.length) {
      return -1; // Not enough image data yet
    }

    _flushText(elements);

    // Transpose column-oriented data to row-oriented 1bpp bitmap.
    // In column format, each column is bytesPerColumn bytes long, and
    // each byte's bits map to vertical dots (MSB = topmost dot).
    // We need to produce a row-oriented bitmap where each row is
    // ceil(numColumns / 8) bytes wide.
    final widthPx = numColumns;
    final heightPx = dotsPerColumn;
    final rowBytes = (widthPx + 7) ~/ 8;
    final imageData = Uint8List(rowBytes * heightPx);

    for (var col = 0; col < numColumns; col++) {
      final colDataStart = pos + headerSize + col * bytesPerColumn;
      for (var dotRow = 0; dotRow < dotsPerColumn; dotRow++) {
        final byteInCol = dotRow ~/ 8;
        final bitInByte = 7 - (dotRow % 8);
        final srcByte = _buffer[colDataStart + byteInCol];
        final isSet = (srcByte >> bitInByte) & 1 == 1;

        if (isSet) {
          final dstByteIndex = dotRow * rowBytes + (col ~/ 8);
          final dstBitIndex = 7 - (col % 8);
          imageData[dstByteIndex] |= (1 << dstBitIndex);
        }
      }
    }

    elements.add(
      ImageElement(widthPx: widthPx, heightPx: heightPx, monoPixels: imageData),
    );

    _lastWasRasterImage = true;
    return pos + headerSize + totalDataBytes;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // FS Command Processor
  // ═══════════════════════════════════════════════════════════════════════════

  /// Processes FS (0x1C) commands.
  int _processFsCommand(int pos, List<PrintElement> elements) {
    if (pos + 1 >= _buffer.length) return -1;

    final cmd = _buffer[pos + 1];

    switch (cmd) {
      // ─── FS p n m — Print NV bit image ─────────────────────────────────
      case kFsPrintNV:
        if (pos + 3 >= _buffer.length) return -1;
        final imageId = _buffer[pos + 2];
        final stored = _nvGraphics[imageId];
        if (stored != null) {
          _flushText(elements);
          elements.add(stored);
        }
        return pos + 4;

      // ─── FS q n [data blocks] — Define NV bit images ──────────────────
      case kFsDefineNV:
        return _processDefineNvGraphics(pos, elements);

      // ─── FS & — Select Kanji mode (skip) ──────────────────────────────
      // ─── FS . — Cancel Kanji mode (skip) ──────────────────────────────
      // ─── All other FS commands → skip FS + cmd byte ────────────────────
      default:
        return pos + 2;
    }
  }

  /// Parses FS q n [xL xH yL yH d1...dk] × n
  /// Defines n NV bit images, stored by sequential ID (1..n).
  int _processDefineNvGraphics(int pos, List<PrintElement> elements) {
    if (pos + 2 >= _buffer.length) return -1;
    final n = _buffer[pos + 2]; // number of images to define
    var cursor = pos + 3;

    for (var i = 1; i <= n; i++) {
      if (cursor + 3 >= _buffer.length) return -1;
      final xL = _buffer[cursor];
      final xH = _buffer[cursor + 1];
      final yL = _buffer[cursor + 2];
      final yH = _buffer[cursor + 3];

      final widthBytes = readUint16LE(xL, xH);
      final heightDots = readUint16LE(yL, yH) * 8; // yL/yH is in 8-dot units
      final dataLen = widthBytes * heightDots ~/ 8;
      cursor += 4;

      if (cursor + dataLen > _buffer.length) return -1;

      final imageData = Uint8List.fromList(
        _buffer.sublist(cursor, cursor + dataLen),
      );

      _nvGraphics[i] = ImageElement(
        widthPx: widthBytes * 8,
        heightPx: heightDots,
        monoPixels: imageData,
      );
      cursor += dataLen;
    }

    return cursor;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // DLE Command Processor
  // ═══════════════════════════════════════════════════════════════════════════

  /// Processes DLE (0x10) real-time commands.
  int _processDleCommand(int pos, List<PrintElement> elements) {
    if (pos + 1 >= _buffer.length) return -1;

    final cmd = _buffer[pos + 1];

    switch (cmd) {
      // ─── DLE EOT n — Transmit real-time status ──────────────────────────
      case kDleEot:
        if (pos + 2 >= _buffer.length) return -1;
        _sendRealtimeStatus(_buffer[pos + 2]);
        return pos + 3;

      // ─── DLE DC4 — EPSON real-time request commands ─────────────────────
      case 0x14:
        return _processDleDc4(pos, elements);

      // Unknown DLE command → skip DLE + cmd
      default:
        return pos + 2;
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Downloaded Graphics (GS ( L / GS 8 L)
  // ═══════════════════════════════════════════════════════════════════════════

  /// Processes GS ( L pL pH m fn [params]
  int _processDownloadGraphics(int pos, List<PrintElement> elements) {
    if (pos + 6 >= _buffer.length) return -1;

    final pL = _buffer[pos + 3];
    final pH = _buffer[pos + 4];
    final paramLength = readUint16LE(pL, pH);
    final totalLength = 5 + paramLength;

    if (pos + totalLength > _buffer.length) return -1;

    if (paramLength < 2) return pos + totalLength;
    final m = _buffer[pos + 5];
    final fn = _buffer[pos + 6];

    // fn=2 (69 dec) — Print downloaded graphics
    if (fn == 2 || fn == 69) {
      final keyId = m;
      final stored = _downloadedGraphics[keyId];
      if (stored != null) {
        _flushText(elements);
        elements.add(stored);
      }
    }
    // fn=67 — Define downloaded graphics
    else if (fn == 67 && paramLength > 6) {
      final keyId = m;
      // Parse raster data: m fn a kc1 kc2 b xL xH yL yH [data]
      if (pos + 14 < _buffer.length) {
        final xL = _buffer[pos + 11];
        final xH = _buffer[pos + 12];
        final yL = _buffer[pos + 13];
        final yH = _buffer[pos + 14];
        final widthBytes = readUint16LE(xL, xH);
        final heightDots = readUint16LE(yL, yH);
        final dataLen = widthBytes * heightDots;
        final dataStart = pos + 15;

        if (dataStart + dataLen <= _buffer.length) {
          _downloadedGraphics[keyId] = ImageElement(
            widthPx: widthBytes * 8,
            heightPx: heightDots,
            monoPixels: Uint8List.fromList(
              _buffer.sublist(dataStart, dataStart + dataLen),
            ),
          );
        }
      }
    }

    return pos + totalLength;
  }

  /// Processes GS 8 L p1 p2 p3 p4 m fn [params] (large-format graphics)
  int _processDownloadGraphics8(int pos, List<PrintElement> elements) {
    // GS(1) 8(1) L(1) p1(1) p2(1) p3(1) p4(1) = 7 bytes header
    if (pos + 6 >= _buffer.length) return -1;

    if (_buffer[pos + 2] != kGsDownloadGraphicsSub) {
      return pos + 2; // Not GS 8 L
    }

    final p1 = _buffer[pos + 3];
    final p2 = _buffer[pos + 4];
    final p3 = _buffer[pos + 5];
    final p4 = _buffer[pos + 6];
    final paramLength = p1 | (p2 << 8) | (p3 << 16) | (p4 << 24);
    final totalLength = 7 + paramLength;

    if (pos + totalLength > _buffer.length) return -1;

    // For now, skip large-format graphics (same logic as GS ( L could be
    // applied, but large format is extremely rare in practice)
    return pos + totalLength;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Status Response Helpers
  // ═══════════════════════════════════════════════════════════════════════════

  /// Sends 4-byte ASB (Automatic Status Back) when GS a n enables it.
  ///
  /// The EPSON OPOS/JPOS driver sends GS a 0xFF to enable full ASB and
  /// expects an immediate 4-byte status response. Without this, the
  /// driver reports PowerState = 2 (offline).
  ///
  /// Response bytes from a healthy TM-m30 (via RE):
  ///   0x14 = drawer HIGH, header marker
  ///   0x00 = no errors
  ///   0x00 = paper not near end
  ///   0x0F = paper present, all clear
  void _sendAsbStatus(int n) {
    if (responseWriter == null || n == 0) return;
    // Any non-zero n value enables ASB — respond with healthy status
    responseWriter!([0x14, 0x00, 0x00, 0x0F]);
  }

  /// Processes DLE DC4 (0x10 0x14) — EPSON real-time request commands.
  ///
  /// These are proprietary EPSON commands for status queries and
  /// print job management. The command format varies but always
  /// starts with DLE DC4 followed by function-specific parameters.
  int _processDleDc4(int pos, List<PrintElement> elements) {
    // DLE DC4 fn a ... — variable length depending on fn
    if (pos + 2 >= _buffer.length) return -1;

    final fn = _buffer[pos + 2];

    // Try to determine command length from known patterns
    switch (fn) {
      case 0x08: // DLE DC4 08 — EPSON status query (10 bytes total)
        if (pos + 10 > _buffer.length) return -1;
        // Respond with healthy status
        responseWriter?.call([0x37, 0x25, 0x00]);
        return pos + 10;

      case 0x06: // DLE DC4 06 — EPSON status query variant (12 bytes total)
        if (pos + 12 > _buffer.length) return -1;
        responseWriter?.call([0x37, 0x5C, 0x30, 0x00]);
        return pos + 12;

      default:
        // Unknown DLE DC4 variant — skip DLE + DC4 + fn
        return pos + 3;
    }
  }

  /// Sends a 1-byte real-time status response for DLE EOT n.
  void _sendRealtimeStatus(int n) {
    if (responseWriter == null) return;

    // DLE EOT n — respond with 0x12 for all status types:
    //   bit 4 = 1 → online
    //   bit 3 = 0 → no error
    //   bit 5 = 0 → paper OK
    // n is ignored — all queries get the same "all OK" response.
    debugPrint('🖨️ DLE EOT n=$n → 0x12');
    responseWriter!([0x12]);
  }

  /// Sends a status response for GS r n.
  void _sendStatusResponse(int n) {
    if (responseWriter == null) return;

    switch (n) {
      case 1 || 49: // Paper sensor status
        responseWriter!([0x00]); // Paper present, not near end
        break;
      case 2 || 50: // Drawer connector status
        responseWriter!([0x00]); // Drawer closed (low)
        break;
    }
  }

  /// Sends a printer ID response for GS I n.
  void _sendPrinterIdResponse(int n) {
    if (responseWriter == null) return;

    switch (n) {
      case 1 || 49: // Printer model ID
        responseWriter!([0x20]); // Generic thermal printer
        break;
      case 2 || 50: // Type ID
        responseWriter!([0x02]); // Receipt printer
        break;
      case 3 || 51: // ROM version
        final version = 'Pocket Paper v1.0'.codeUnits;
        responseWriter!(version);
        break;
    }
  }
}
