import 'dart:typed_data';
import 'dart:ui' show TextAlign;

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_paper/decoder/esc_pos_decoder.dart';
import 'package:pocket_paper/models/print_elements.dart';

Uint8List bytes(List<int> b) => Uint8List.fromList(b);

Uint8List ascii(String s) => Uint8List.fromList(s.codeUnits);

const esc = 0x1B;
const gs = 0x1D;

void main() {
  late EscPosDecoder decoder;

  setUp(() => decoder = EscPosDecoder());

  List<T> decodeAll<T extends PrintElement>(List<int> data) =>
      decoder.decode(bytes(data)).whereType<T>().toList();

  group('text', () {
    test('a plain line becomes one left-aligned TextElement', () {
      final text = decodeAll<TextElement>('Espresso 3.50\n'.codeUnits);

      expect(text, hasLength(1));
      expect(text.single.text, 'Espresso 3.50');
      expect(text.single.alignment, TextAlign.left);
      expect(text.single.bold, isFalse);
    });

    test('ESC E toggles bold per line', () {
      final text = decodeAll<TextElement>([
        esc,
        0x45,
        1,
        ...'TOTAL\n'.codeUnits,
        esc,
        0x45,
        0,
        ...'thanks\n'.codeUnits,
      ]);

      expect(text.map((t) => t.bold), [true, false]);
    });

    test('ESC a sets alignment', () {
      final text = decodeAll<TextElement>([
        esc,
        0x61,
        1,
        ...'centre\n'.codeUnits,
        esc,
        0x61,
        2,
        ...'right\n'.codeUnits,
      ]);

      expect(text.map((t) => t.alignment), [TextAlign.center, TextAlign.right]);
    });

    test('GS ! scales width (high nibble) and height (low nibble)', () {
      final text = decodeAll<TextElement>([
        gs,
        0x21,
        0x10,
        ...'WIDE\n'.codeUnits,
        gs,
        0x21,
        0x01,
        ...'TALL\n'.codeUnits,
        gs,
        0x21,
        0x21,
        ...'BOTH\n'.codeUnits,
      ]);

      expect(text.map((t) => (t.widthMultiplier, t.heightMultiplier)), [
        (2, 1),
        (1, 2),
        (3, 2),
      ]);
    });

    test('ESC @ resets formatting', () {
      final text = decodeAll<TextElement>([
        esc,
        0x45,
        1,
        esc,
        0x61,
        1,
        esc,
        0x40,
        ...'plain\n'.codeUnits,
      ]);

      expect(text.single.bold, isFalse);
      expect(text.single.alignment, TextAlign.left);
    });
  });

  group('paper control', () {
    test('GS V 0 emits a full cut', () {
      final cuts = decodeAll<CutElement>([...'bye\n'.codeUnits, gs, 0x56, 0]);

      expect(cuts, hasLength(1));
      expect(cuts.single.partial, isFalse);
    });

    test('GS V 1 emits a partial cut', () {
      final cuts = decodeAll<CutElement>([gs, 0x56, 1]);

      expect(cuts.single.partial, isTrue);
    });
  });

  group('symbols', () {
    test('GS ( k stores and prints a QR code', () {
      const payload = 'https://example.com';
      final store = payload.length + 3;
      final qr = decodeAll<QrCodeElement>([
        gs,
        0x28,
        0x6B,
        store & 0xFF,
        store >> 8,
        0x31,
        0x50,
        0x30,
        ...payload.codeUnits,
        gs,
        0x28,
        0x6B,
        3,
        0,
        0x31,
        0x51,
        0x30,
      ]);

      expect(qr.single.data, payload);
    });

    test('GS k (function B) prints a CODE128 barcode', () {
      const payload = '{B12345';
      final barcodes = decodeAll<BarcodeElement>([
        gs,
        0x6B,
        73,
        payload.length,
        ...payload.codeUnits,
      ]);

      expect(barcodes.single.type, BarcodeType.code128);
      expect(barcodes.single.printableData, '12345');
    });

    test('CODE128 code set C bytes print as digit pairs', () {
      final barcodes = decodeAll<BarcodeElement>([
        gs,
        0x6B,
        73,
        5,
        0x7B,
        0x43,
        12,
        34,
        5,
      ]);

      expect(barcodes.single.printableData, '123405');
    });

    test('other symbologies print their data unchanged', () {
      final barcodes = decodeAll<BarcodeElement>([
        gs,
        0x6B,
        4,
        ...'A{B1'.codeUnits,
        0,
      ]);

      expect(barcodes.single.type, BarcodeType.code39);
      expect(barcodes.single.printableData, 'A{B1');
    });
  });

  group('raster images', () {
    List<int> raster(int widthBytes, int height, int fill) => [
      gs,
      0x76,
      0x30,
      0,
      widthBytes & 0xFF,
      widthBytes >> 8,
      height & 0xFF,
      height >> 8,
      ...List.filled(widthBytes * height, fill),
    ];

    test('GS v 0 decodes to an image of the declared size', () {
      final images = decodeAll<ImageElement>(raster(2, 3, 0xFF));

      expect(images.single.widthPx, 16);
      expect(images.single.heightPx, 3);
      expect(images.single.monoPixels, hasLength(6));
    });

    test('consecutive strips of equal width merge into one image', () {
      final images = decodeAll<ImageElement>([
        ...raster(2, 3, 0xFF),
        ...raster(2, 2, 0x00),
      ]);

      expect(images, hasLength(1));
      expect(images.single.heightPx, 5);
    });
  });

  group('streaming', () {
    test('a command split across TCP chunks is decoded once complete', () {
      final first = decoder.decode(bytes([esc]));
      final second = decoder.decode(bytes([0x45, 1, ...'split\n'.codeUnits]));

      expect(first, isEmpty);
      expect(second.whereType<TextElement>().single.bold, isTrue);
    });

    test('text without a line feed is held until the line ends', () {
      expect(decoder.decode(ascii('half')), isEmpty);

      final text = decoder.decode(ascii(' line\n')).whereType<TextElement>();

      expect(text.single.text, 'half line');
    });

    test('reset drops buffered state', () {
      decoder.decode(bytes([esc, 0x45, 1, ...'pending'.codeUnits]));
      decoder.reset();

      final text = decoder.decode(ascii('fresh\n')).whereType<TextElement>();

      expect(text.single.text, 'fresh');
      expect(text.single.bold, isFalse);
    });
  });
}
