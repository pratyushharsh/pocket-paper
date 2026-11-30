import 'dart:io';

// ─────────────────────────────────────────────────────────────────────────────
// Network Utilities — Device IP address discovery for status bar display.
// ─────────────────────────────────────────────────────────────────────────────

/// Returns the best non-loopback IPv4 address of this device using a weighted heuristic.
///
/// Prioritizes physical interfaces (en0, wlan0, eth0) and private IP ranges
/// (192.168.x.x, 10.x.x.x) over virtual interfaces (utun, awdl, docker).
Future<String> getDeviceIpAddress() async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
    );

    if (interfaces.isEmpty) return '127.0.0.1';

    // Heuristics for scoring interfaces
    final candidates = <_IpCandidate>[];

    for (final interface in interfaces) {
      final name = interface.name.toLowerCase();

      for (final addr in interface.addresses) {
        if (addr.isLoopback) continue;

        double score = 0;

        // 1. Priority by interface name
        if (name.contains('en') ||
            name.contains('wlan') ||
            name.contains('eth') ||
            name.contains('wi-fi') ||
            name.contains('ethernet')) {
          score += 10;
        }

        // 2. Deprioritize virtual/system-internal interfaces
        if (name.contains('utun') ||
            name.contains('awdl') ||
            name.contains('vbox') ||
            name.contains('docker') ||
            name.contains('vmnet') ||
            name.contains('bridge')) {
          score -= 15;
        }

        // 3. Priority by IP address range (standard private LAN ranges)
        final ip = addr.address;
        if (ip.startsWith('192.168.') || ip.startsWith('10.')) {
          score += 5;
        } else if (ip.startsWith('172.')) {
          // Check for 172.16.0.0 – 172.31.255.255
          final parts = ip.split('.');
          if (parts.length == 4) {
            final second = int.tryParse(parts[1]) ?? 0;
            if (second >= 16 && second <= 31) score += 4;
          }
        }

        candidates.add(_IpCandidate(ip, score));
      }
    }

    if (candidates.isEmpty) return '127.0.0.1';

    // Sort by score descending
    candidates.sort((a, b) => b.score.compareTo(a.score));
    return candidates.first.address;
  } catch (e) {
    return '127.0.0.1';
  }
}

/// Returns all non-loopback IPv4 addresses for display purposes, sorted by relevance.
Future<List<String>> getAllDeviceIpAddresses() async {
  final candidates = <_IpCandidate>[];
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
    );
    for (final interface in interfaces) {
      for (final addr in interface.addresses) {
        if (!addr.isLoopback) {
          // Re-use logic or just list them. We'll list them with interface name.
          candidates.add(
            _IpCandidate('${addr.address} (${interface.name})', 0),
          );
        }
      }
    }
  } catch (_) {}

  if (candidates.isEmpty) {
    return ['127.0.0.1 (loopback)'];
  }
  return candidates.map((c) => c.address).toList();
}

class _IpCandidate {
  final String address;
  final double score;
  _IpCandidate(this.address, this.score);
}
