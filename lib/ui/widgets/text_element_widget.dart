import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;

import '../../models/print_elements.dart';

// ─────────────────────────────────────────────────────────────────────────────
// TextElementWidget — Renders a TextElement on the virtual paper roll.
// Maps ESC/POS formatting to Flutter TextStyle and TextAlign.
//
// Supports: bold, underline, alignment, size multipliers, font A/B,
//           reverse (white-on-black), upside-down, 90° rotation,
//           character spacing, color, and user-defined characters (ESC &).
// ─────────────────────────────────────────────────────────────────────────────

class TextElementWidget extends StatelessWidget {
  final TextElement element;

  const TextElementWidget({super.key, required this.element});

  @override
  Widget build(BuildContext context) {
    // Base font size — Font A (~12px at 1x), Font B (~9px at 1x)
    final baseFontSize = element.fontB ? 10.0 : 13.0;
    final fontSize = baseFontSize * element.heightMultiplier;

    // Character spacing: ESC SP sets extra right-side spacing in dots.
    // We approximate 1 dot ≈ 0.35px for screen rendering.
    final extraSpacing = element.charSpacing > 0
        ? element.charSpacing * 0.35
        : 0.0;

    // The font size already scales glyphs by the height multiplier in both
    // directions, so the remaining horizontal stretch is width / height.
    // ESC/POS scales the two axes independently (GS !).
    final horizontalScale = element.widthMultiplier / element.heightMultiplier;
    final letterSpacing = extraSpacing * element.heightMultiplier;

    // Determine text color
    Color textColor;
    if (element.reverse) {
      textColor = Colors.white;
    } else if (element.printColor == 1) {
      textColor = const Color(0xFFCC0000); // Red
    } else {
      textColor = Colors.black87;
    }

    final style = TextStyle(
      fontFamily: 'RobotoMono',
      fontSize: fontSize,
      fontWeight: element.bold ? FontWeight.w700 : FontWeight.w400,
      color: textColor,
      decoration: element.underline ? TextDecoration.underline : null,
      decorationColor: textColor,
      letterSpacing: letterSpacing > 0 ? letterSpacing : null,
      height: 1.1,
    );

    // Build the line content using RichText to support inline custom characters
    final spans = <InlineSpan>[];
    final customChars = element.userChars;

    if (customChars == null || customChars.isEmpty) {
      // Simple text if no custom characters active
      spans.add(TextSpan(text: element.text, style: style));
    } else {
      // Mixed text and custom characters
      for (int i = 0; i < element.text.length; i++) {
        final charCode = element.text.codeUnitAt(i);
        if (customChars.containsKey(charCode)) {
          // Render custom character as a Bitmap
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: _UserDefinedCharWidget(
                bitmap: customChars[charCode]!,
                color: textColor,
                heightMultiplier: element.heightMultiplier,
                widthMultiplier: element.widthMultiplier,
                isFontB: element.fontB,
              ),
            ),
          );
        } else {
          // Render regular character
          spans.add(TextSpan(text: element.text[i], style: style));
        }
      }
    }

    Widget textWidget = RichText(
      text: TextSpan(children: spans),
      textAlign: element.alignment,
    );

    // Wrap in reverse container (black background) if reverse mode
    if (element.reverse) {
      textWidget = Container(
        width: double.infinity,
        color: Colors.black87,
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: textWidget,
      );
    } else {
      textWidget = SizedBox(width: double.infinity, child: textWidget);
    }

    // Stretch or squeeze horizontally: lay the line out in a box whose width
    // is the paper width divided by the scale, then scale it back so that it
    // covers exactly the paper width. Wrapping and alignment stay correct.
    if (horizontalScale != 1) {
      final scaled = textWidget;
      textWidget = LayoutBuilder(
        builder: (context, constraints) {
          final layoutWidth = constraints.maxWidth / horizontalScale;
          return SizedBox(
            width: constraints.maxWidth,
            child: OverflowBox(
              fit: OverflowBoxFit.deferToChild,
              alignment: Alignment.topLeft,
              minWidth: layoutWidth,
              maxWidth: layoutWidth,
              child: Transform(
                transform: Matrix4.diagonal3Values(horizontalScale, 1, 1),
                child: scaled,
              ),
            ),
          );
        },
      );
    }

    // Apply rotation transforms
    if (element.upsideDown || element.rotated90) {
      textWidget = Transform.rotate(
        angle:
            (element.upsideDown ? math.pi : 0) +
            (element.rotated90 ? math.pi / 2 : 0),
        child: textWidget,
      );
    }

    return textWidget;
  }
}

/// Renders a 1bpp vertical-format bitmap character defined via ESC &.
class _UserDefinedCharWidget extends StatelessWidget {
  final Uint8List bitmap;
  final Color color;
  final int heightMultiplier;
  final int widthMultiplier;
  final bool isFontB;

  const _UserDefinedCharWidget({
    required this.bitmap,
    required this.color,
    required this.heightMultiplier,
    required this.widthMultiplier,
    required this.isFontB,
  });

  @override
  Widget build(BuildContext context) {
    // 1 dot ≈ 0.35px at screen density.
    // ESC & characters are usually:
    // Font A: 12 (width) x 24 (height) dots
    // Font B: 9 (width) x 17 (height) dots
    final dotSize = 0.35;

    // Determine dimensions from bitmap length and Y-bytes (always 3 for ESC/POS standard fonts)
    const yBytes = 3;
    final totalDotsHeight = (isFontB ? 17 : 24);
    final widthDots = bitmap.length ~/ yBytes;

    final w = widthDots * dotSize * widthMultiplier;
    final h = totalDotsHeight * dotSize * heightMultiplier;

    return CustomPaint(
      size: Size(w, h),
      painter: _BitmapPainter(
        bitmap: bitmap,
        color: color,
        yBytes: yBytes,
        widthDots: widthDots,
        heightDots: totalDotsHeight,
      ),
    );
  }
}

class _BitmapPainter extends CustomPainter {
  final Uint8List bitmap;
  final Color color;
  final int yBytes;
  final int widthDots;
  final int heightDots;

  _BitmapPainter({
    required this.bitmap,
    required this.color,
    required this.yBytes,
    required this.widthDots,
    required this.heightDots,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final dotW = size.width / widthDots;
    final dotH = size.height / heightDots;

    for (int x = 0; x < widthDots; x++) {
      for (int yByte = 0; yByte < yBytes; yByte++) {
        final byte = bitmap[x * yBytes + yByte];
        for (int bit = 0; bit < 8; bit++) {
          final yDot = yByte * 8 + bit;
          if (yDot >= heightDots) break;

          // Check if bit is set (bit 7 is top dot of the byte)
          if ((byte & (0x80 >> bit)) != 0) {
            canvas.drawRect(
              Rect.fromLTWH(x * dotW, yDot * dotH, dotW, dotH),
              paint,
            );
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(_BitmapPainter oldDelegate) =>
      bitmap != oldDelegate.bitmap || color != oldDelegate.color;
}
