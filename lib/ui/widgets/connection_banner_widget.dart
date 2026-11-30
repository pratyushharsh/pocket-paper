import 'package:flutter/material.dart';

import '../../models/print_elements.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ConnectionBannerWidget — Inline banner on the paper roll showing when a
// client connects or disconnects. Color-coded green/red with IP and timestamp.
// ─────────────────────────────────────────────────────────────────────────────

class ConnectionBannerWidget extends StatelessWidget {
  final ConnectionBannerElement element;

  const ConnectionBannerWidget({super.key, required this.element});

  @override
  Widget build(BuildContext context) {
    final isConnect = element.isConnect;
    final color = isConnect ? const Color(0xFF4CAF50) : const Color(0xFF9E9E9E);
    final bgColor = isConnect
        ? const Color(0xFF4CAF50).withValues(alpha: 0.08)
        : const Color(0xFF9E9E9E).withValues(alpha: 0.06);
    final borderColor = color.withValues(alpha: 0.25);

    final time =
        '${element.timestamp.hour.toString().padLeft(2, '0')}:'
        '${element.timestamp.minute.toString().padLeft(2, '0')}:'
        '${element.timestamp.second.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: borderColor, width: 0.5),
        ),
        child: Row(
          children: [
            Icon(
              isConnect ? Icons.login_rounded : Icons.logout_rounded,
              size: 13,
              color: color,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${isConnect ? "Connected" : "Disconnected"}: ${element.clientAddress}',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: color,
                  letterSpacing: 0.3,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              time,
              style: TextStyle(
                fontSize: 9,
                color: color.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
