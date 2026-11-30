// ─────────────────────────────────────────────────────────────────────────────
// Byte Utilities — Hex formatting, ASCII display, and byte manipulation
// helpers used throughout the virtual printer for debugging and display.
// ─────────────────────────────────────────────────────────────────────────────

/// Converts a list of bytes into a formatted hex string.
///
/// Example: `[0x1B, 0x40, 0x48]` → `"1B 40 48"`
String bytesToHex(List<int> bytes) {
  return bytes
      .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(' ');
}

/// Returns the ASCII character for a byte if it's printable (0x20–0x7E),
/// otherwise returns a dot (`.`) placeholder.
String toAsciiSafe(int byte) {
  if (byte >= 0x20 && byte <= 0x7E) {
    return String.fromCharCode(byte);
  }
  return '.';
}

/// Formats a byte buffer into a classic hex dump layout:
/// ```
/// 00000000  1B 40 48 65 6C 6C 6F 20  57 6F 72 6C 64 0A 1B 45  |.@Hello World..E|
/// 00000010  01 42 6F 6C 64 0A 1B 45  00 0A                     |.Bold..E..|
/// ```
String formatHexDump(List<int> bytes) {
  final buffer = StringBuffer();
  for (var offset = 0; offset < bytes.length; offset += 16) {
    // Offset column
    buffer.write(offset.toRadixString(16).padLeft(8, '0'));
    buffer.write('  ');

    // Hex bytes (two groups of 8)
    for (var i = 0; i < 16; i++) {
      if (i == 8) buffer.write(' ');
      if (offset + i < bytes.length) {
        buffer.write(
          bytes[offset + i].toRadixString(16).padLeft(2, '0').toUpperCase(),
        );
        buffer.write(' ');
      } else {
        buffer.write('   ');
      }
    }

    // ASCII column
    buffer.write(' |');
    for (var i = 0; i < 16 && offset + i < bytes.length; i++) {
      buffer.write(toAsciiSafe(bytes[offset + i]));
    }
    buffer.write('|');
    buffer.writeln();
  }
  return buffer.toString();
}

/// Extracts a 16-bit little-endian unsigned integer from two bytes.
int readUint16LE(int low, int high) => (high << 8) | low;
