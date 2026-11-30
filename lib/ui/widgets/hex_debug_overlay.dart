import 'package:flutter/material.dart';

import '../../controller/print_job_controller.dart';
import '../../utils/byte_utils.dart';

// ─────────────────────────────────────────────────────────────────────────────
// HexDebugOverlay — Shows the raw hex dump of received bytes alongside
// the rendered receipt. Color-codes command sequences for easy debugging.
// ─────────────────────────────────────────────────────────────────────────────

class HexDebugOverlay extends StatelessWidget {
  final PrintJobController controller;
  const HexDebugOverlay({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final bytes = controller.rawBytes;

        return Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0D1117), // GitHub dark bg
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF30363D)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ─── Header ───────────────────────────────────────────
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xFF161B22),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.memory,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Raw Hex Data',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFC9D1D9),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${bytes.length} bytes',
                      style: TextStyle(
                        fontFamily: 'RobotoMono',
                        fontSize: 11,
                        color: const Color(0xFF8B949E),
                      ),
                    ),
                  ],
                ),
              ),

              // ─── Hex dump content ─────────────────────────────────
              Expanded(
                child: bytes.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.code_off,
                              size: 40,
                              color: const Color(0xFF30363D),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'No data received yet',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                color: const Color(0xFF484F58),
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: (bytes.length / 16).ceil(),
                        itemBuilder: (context, index) {
                          return _buildHexLine(bytes, index * 16);
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHexLine(List<int> bytes, int offset) {
    final lineBytes = bytes.sublist(
      offset,
      (offset + 16).clamp(0, bytes.length),
    );

    // Build hex part
    final hexParts = <InlineSpan>[];
    for (var i = 0; i < 16; i++) {
      if (i == 8) {
        hexParts.add(const TextSpan(text: ' '));
      }
      if (i < lineBytes.length) {
        final b = lineBytes[i];
        Color color;
        if (b == 0x1B) {
          color = const Color(0xFFFF7B72); // ESC — red
        } else if (b == 0x1D) {
          color = const Color(0xFFFFA657); // GS — orange
        } else if (b == 0x0A || b == 0x0D) {
          color = const Color(0xFF79C0FF); // LF/CR — blue
        } else if (b >= 0x20 && b <= 0x7E) {
          color = const Color(0xFFC9D1D9); // Printable — default
        } else {
          color = const Color(0xFF7EE787); // Other control — green
        }
        hexParts.add(
          TextSpan(
            text: '${b.toRadixString(16).padLeft(2, '0').toUpperCase()} ',
            style: TextStyle(
              fontFamily: 'RobotoMono',
              fontSize: 11,
              color: color,
            ),
          ),
        );
      } else {
        hexParts.add(
          TextSpan(
            text: '   ',
            style: TextStyle(fontFamily: 'RobotoMono', fontSize: 11),
          ),
        );
      }
    }

    // Build ASCII part
    final asciiStr = lineBytes.map((b) => toAsciiSafe(b)).join();

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          // Offset
          SizedBox(
            width: 60,
            child: Text(
              offset.toRadixString(16).padLeft(8, '0'),
              style: TextStyle(
                fontFamily: 'RobotoMono',
                fontSize: 11,
                color: const Color(0xFF484F58),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Hex bytes
          Expanded(flex: 3, child: Text.rich(TextSpan(children: hexParts))),
          const SizedBox(width: 8),
          // ASCII
          SizedBox(
            width: 130,
            child: Text(
              '|$asciiStr|',
              style: TextStyle(
                fontFamily: 'RobotoMono',
                fontSize: 11,
                color: const Color(0xFF8B949E),
              ),
              overflow: TextOverflow.clip,
            ),
          ),
        ],
      ),
    );
  }
}
