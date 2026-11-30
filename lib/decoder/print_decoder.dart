import 'dart:typed_data';

import '../models/print_elements.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PrintDecoder — Abstract interface for print protocol decoders.
//
// This follows the Strategy pattern: the PrintServer holds a reference to a
// PrintDecoder and delegates all byte-stream interpretation to it. New
// protocol decoders (e.g., A4 PCL, Star PRNT) can be plugged in by
// implementing this interface.
// ─────────────────────────────────────────────────────────────────────────────

abstract class PrintDecoder {
  /// Process a chunk of incoming raw bytes.
  ///
  /// Returns a list of decoded [PrintElement]s that should be rendered on
  /// the virtual paper. The decoder maintains internal state (formatting,
  /// partial command buffers) between calls — consecutive calls with byte
  /// chunks from the same TCP stream will produce a coherent output.
  ///
  /// May return an empty list if the bytes are part of an incomplete command
  /// that requires more data.
  List<PrintElement> decode(Uint8List data);

  /// Reset all internal state to defaults.
  ///
  /// Called when the server starts a new connection or the user clears the
  /// paper roll.
  void reset();

  /// Human-readable name of this decoder (for UI display / logging).
  String get name;
}
