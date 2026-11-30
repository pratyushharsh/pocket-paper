import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../models/print_elements.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ImageElementWidget — Converts monochrome 1-bit-per-pixel ESC/POS raster
// data into a visible RGBA image and renders it on the paper roll.
// ─────────────────────────────────────────────────────────────────────────────

class ImageElementWidget extends StatefulWidget {
  final ImageElement element;

  const ImageElementWidget({super.key, required this.element});

  @override
  State<ImageElementWidget> createState() => _ImageElementWidgetState();
}

class _ImageElementWidgetState extends State<ImageElementWidget> {
  ui.Image? _decodedImage;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _decodeImage();
  }

  @override
  void didUpdateWidget(ImageElementWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.element != widget.element) {
      _decodeImage();
    }
  }

  Future<void> _decodeImage() async {
    try {
      final image = await _decodeMonoImage();
      if (mounted) {
        setState(() {
          _decodedImage = image;
          _hasError = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _hasError = true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_hasError) {
      return Container(
        height: 40,
        alignment: Alignment.center,
        child: Text(
          'Image decode error',
          style: TextStyle(color: Colors.red.shade300, fontSize: 10),
        ),
      );
    }

    if (_decodedImage == null) {
      return SizedBox(
        height: widget.element.heightPx.toDouble().clamp(10, 400),
        child: const Center(
          child: SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 1.5),
          ),
        ),
      );
    }

    // Render the image at the full available width, scaling height
    // proportionally. This avoids fractional-pixel gaps that occur when
    // using raw source pixel dimensions on HiDPI displays.
    return LayoutBuilder(
      builder: (context, constraints) {
        final displayWidth = constraints.maxWidth;
        final aspectRatio = widget.element.widthPx / widget.element.heightPx;
        final displayHeight = displayWidth / aspectRatio;

        return SizedBox(
          width: displayWidth,
          height: displayHeight,
          child: RawImage(
            image: _decodedImage,
            fit: BoxFit.fill, // Fill exactly — no fractional gaps
            filterQuality: FilterQuality.none, // Crisp pixel rendering
          ),
        );
      },
    );
  }

  /// Converts 1-bit-per-pixel monochrome data to RGBA pixels and creates
  /// a `ui.Image` for rendering.
  ///
  /// In ESC/POS raster format:
  ///   - Each byte contains 8 horizontal pixels, MSB first
  ///   - A set bit (1) = black dot, cleared bit (0) = white (paper)
  Future<ui.Image> _decodeMonoImage() {
    final completer = Completer<ui.Image>();
    final width = widget.element.widthPx;
    final height = widget.element.heightPx;
    final widthBytes = (width + 7) ~/ 8;

    // 4 bytes per pixel (RGBA)
    final rgba = Uint8List(width * height * 4);

    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final byteIndex = y * widthBytes + (x ~/ 8);
        final bitIndex = 7 - (x % 8); // MSB first

        bool isBlack = false;
        if (byteIndex < widget.element.monoPixels.length) {
          isBlack = (widget.element.monoPixels[byteIndex] >> bitIndex) & 1 == 1;
        }

        // decodeImageFromPixels expects premultiplied alpha, so paper pixels
        // must stay fully zero (transparent) for the paper colour to show
        // through. Only black dots are written.
        if (isBlack) {
          rgba[(y * width + x) * 4 + 3] = 255; // opaque black
        }
      }
    }

    ui.decodeImageFromPixels(rgba, width, height, ui.PixelFormat.rgba8888, (
      ui.Image image,
    ) {
      completer.complete(image);
    });

    return completer.future;
  }
}
