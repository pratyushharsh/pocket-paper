// ─────────────────────────────────────────────────────────────────────────────
// ESC/POS Command Constants — Byte values for all supported printer commands.
//
// Reference: Epson ESC/POS Application Programming Guide
// https://reference.epson-biz.com/modules/ref_escpos/index.php
// ─────────────────────────────────────────────────────────────────────────────

/// Control characters
const int kLF = 0x0A; // Line Feed
const int kCR = 0x0D; // Carriage Return
const int kESC = 0x1B; // Escape — prefix for ESC commands
const int kGS = 0x1D; // Group Separator — prefix for GS commands
const int kFS = 0x1C; // File Separator — used for some Kanji commands
const int kHT = 0x09; // Horizontal Tab
const int kFF = 0x0C; // Form Feed

// ─────────────────────────────────────────────────────────────────────────────
// ESC Commands (prefix 0x1B)
// ─────────────────────────────────────────────────────────────────────────────

/// ESC @ — Initialize printer (reset to default settings)
const int kEscInit = 0x40; // '@'

/// ESC ! n — Select print mode(s) via bitmask
/// Bit 0: Font B, Bit 3: Bold, Bit 4: Double-height, Bit 5: Double-width, Bit 7: Underline
const int kEscPrintMode = 0x21; // '!'

/// ESC E n — Turn emphasized (bold) mode on/off
/// n LSB: 0=off, 1=on
const int kEscBold = 0x45; // 'E'

/// ESC - n — Turn underline mode on/off
/// 0=off, 1=1-dot, 2=2-dot
const int kEscUnderline = 0x2D; // '-'

/// ESC a n — Select justification (alignment)
/// 0=left, 1=center, 2=right
const int kEscAlign = 0x61; // 'a'

/// ESC d n — Print and feed n lines
const int kEscFeedLines = 0x64; // 'd'

/// ESC J n — Print and feed n dots
const int kEscFeedDots = 0x4A; // 'J'

/// ESC t n — Select character code table (codepage)
const int kEscCodePage = 0x74; // 't'

/// ESC M n — Select character font
/// 0=Font A, 1=Font B, 2=Font C (if available)
const int kEscFont = 0x4D; // 'M'

/// ESC p m t1 t2 — Generate pulse (cash drawer kick)
const int kEscPulse = 0x70; // 'p'

// ─────────────────────────────────────────────────────────────────────────────
// GS Commands (prefix 0x1D)
// ─────────────────────────────────────────────────────────────────────────────

/// GS ! n — Select character size
/// Bits 0-3: width multiplier (0–7 → 1x–8x)
/// Bits 4-7: height multiplier (0–7 → 1x–8x)
const int kGsCharSize = 0x21; // '!'

/// GS V m — Select cut mode and cut paper
/// m=0: Full cut, m=1: Partial cut
/// m=65(0x41): Feed and full cut, m=66(0x42): Feed and partial cut
const int kGsCut = 0x56; // 'V'

/// GS v 0 — Print raster bit image (legacy, widely supported)
const int kGsRasterImage = 0x76; // 'v' (followed by '0')
const int kGsRasterImageSub = 0x30; // '0'

/// GS k — Print barcode
const int kGsBarcode = 0x6B; // 'k'

/// GS h n — Set barcode height (in dots)
const int kGsBarcodeHeight = 0x68; // 'h'

/// GS w n — Set barcode module width (1–6)
const int kGsBarcodeWidth = 0x77; // 'w'

/// GS H n — Select HRI character print position
/// 0=None, 1=Above, 2=Below, 3=Both
const int kGsHriPosition = 0x48; // 'H'

/// GS ( k — Define and print 2D symbols (QR Code, PDF417, etc.)
const int kGsSymbol2D = 0x28; // '('
const int kGsSymbol2DSub = 0x6B; // 'k'

// ─────────────────────────────────────────────────────────────────────────────
// QR Code sub-command function numbers (inside GS ( k)
// ─────────────────────────────────────────────────────────────────────────────

/// QR Code symbol type identifier
const int kQrSymbolType = 0x31; // cn = 49

/// fn = 65 — Select QR code model
const int kQrFnSelectModel = 65;

/// fn = 67 — Set module size
const int kQrFnModuleSize = 67;

/// fn = 69 — Set error correction level
const int kQrFnErrorCorrection = 69;

/// fn = 80 — Store data in symbol storage area
const int kQrFnStoreData = 80;

/// fn = 81 — Print symbol data
const int kQrFnPrintSymbol = 81;

// ─────────────────────────────────────────────────────────────────────────────
// ESC — Text Formatting (additional commands)
// ─────────────────────────────────────────────────────────────────────────────

/// ESC SP n — Set right-side character spacing (0–255 dots)
const int kEscCharSpacing = 0x20; // ' '

/// ESC { n — Turn upside-down printing mode on/off
/// n LSB: 0=off, 1=on
const int kEscUpsideDown = 0x7B; // '{'

/// ESC V n — Turn 90° clockwise rotation on/off
/// n: 0=off, 1=on
const int kEscRotate90 = 0x56; // 'V'

/// ESC % n — Select/cancel user-defined character set
/// n LSB: 0=cancel, 1=select
const int kEscSelectUserChars = 0x25; // '%'

/// ESC & y c1 c2 [x1 d1...d(y*x1)]...[xk d1...d(y*xk)] — Define user-defined characters
const int kEscDefineUserChars = 0x26; // '&'

/// ESC ? n — Cancel user-defined characters
const int kEscCancelUserChars = 0x3F; // '?'

/// ESC r n — Select print color
/// 0=black, 1=red (on 2-color printers)
const int kEscColor = 0x72; // 'r'

// ─────────────────────────────────────────────────────────────────────────────
// ESC — Line Spacing
// ─────────────────────────────────────────────────────────────────────────────

/// ESC 2 — Select default line spacing (~3.75mm / ~30 dots)
const int kEscDefaultSpacing = 0x32; // '2'

/// ESC 3 n — Set line spacing to n dots (0–255)
const int kEscCustomSpacing = 0x33; // '3'

// ─────────────────────────────────────────────────────────────────────────────
// ESC — Print Position
// ─────────────────────────────────────────────────────────────────────────────

/// ESC $ nL nH — Set absolute print position (in dots from left margin)
const int kEscAbsolutePos = 0x24; // '$'

/// ESC \ nL nH — Set relative print position (signed offset from current)
const int kEscRelativePos = 0x5C; // '\'

/// ESC D [n1…nk] NUL — Set horizontal tab positions
const int kEscSetTabStops = 0x44; // 'D'

// ─────────────────────────────────────────────────────────────────────────────
// ESC — Bit Image (column format)
// ─────────────────────────────────────────────────────────────────────────────

/// ESC * m nL nH [data] — Select bit-image mode (column format)
/// m: 0=8-dot single, 1=8-dot double, 32=24-dot single, 33=24-dot double
const int kEscBitImage = 0x2A; // '*'

// ─────────────────────────────────────────────────────────────────────────────
// GS — Text Formatting (additional commands)
// ─────────────────────────────────────────────────────────────────────────────

/// GS B n — Turn white/black reverse printing mode on/off
/// n LSB: 0=off, 1=on
const int kGsReverse = 0x42; // 'B'

/// GS f n — Select font for HRI characters
/// 0=Font A, 1=Font B
const int kGsHriFont = 0x66; // 'f'

/// GS b n — Turn smoothing mode on/off
const int kGsSmoothing = 0x62; // 'b'

// ─────────────────────────────────────────────────────────────────────────────
// GS — Downloaded / NV Graphics
// ─────────────────────────────────────────────────────────────────────────────

/// GS ( L pL pH m fn [params] — Define and print download graphics
const int kGsDownloadGraphicsSub = 0x4C; // 'L'

/// GS 8 L p1 p2 p3 p4 m fn [params] — Define and print download graphics (large)
const int kGsDownloadGraphics8 = 0x38; // '8'

// ─────────────────────────────────────────────────────────────────────────────
// FS — NV Graphics
// ─────────────────────────────────────────────────────────────────────────────

/// FS p n m — Print NV bit image #n in mode m
const int kFsPrintNV = 0x70; // 'p'

/// FS q n [data blocks] — Define NV bit images
const int kFsDefineNV = 0x71; // 'q'

// ─────────────────────────────────────────────────────────────────────────────
// DLE — Real-time Commands
// ─────────────────────────────────────────────────────────────────────────────

/// DLE prefix byte for real-time commands
const int kDLE = 0x10;

/// DLE EOT n — Transmit real-time status (paper, drawer, errors)
const int kDleEot = 0x04;

// ─────────────────────────────────────────────────────────────────────────────
// GS — Status Commands
// ─────────────────────────────────────────────────────────────────────────────

/// GS a n — Enable/disable automatic status back (ASB)
const int kGsAsb = 0x61; // 'a'

/// GS r n — Transmit status (paper sensor, drawer)
const int kGsTransmitStatus = 0x72; // 'r'

/// GS I n — Transmit printer ID
const int kGsPrinterId = 0x49; // 'I'

// ─────────────────────────────────────────────────────────────────────────────
// 2D Symbol types (inside GS ( k)
// ─────────────────────────────────────────────────────────────────────────────

/// PDF417 symbol type identifier
const int kPdf417SymbolType = 0x30; // cn = 48

/// DataMatrix symbol type identifier
const int kDataMatrixSymbolType = 0x36; // cn = 54

// ─────────────────────────────────────────────────────────────────────────────
// Barcode type mapping (GS k m)
// ─────────────────────────────────────────────────────────────────────────────

/// Maps the GS k barcode type byte to a human-readable symbology.
/// Format A: m = 0–6, data terminated by NUL
/// Format B: m = 65–73, followed by length byte
const Map<int, String> kBarcodeTypes = {
  0: 'UPC-A',
  1: 'UPC-E',
  2: 'EAN13',
  3: 'EAN8',
  4: 'CODE39',
  5: 'ITF',
  6: 'CODABAR',
  65: 'UPC-A',
  66: 'UPC-E',
  67: 'EAN13',
  68: 'EAN8',
  69: 'CODE39',
  70: 'ITF',
  71: 'CODABAR',
  72: 'CODE93',
  73: 'CODE128',
};
