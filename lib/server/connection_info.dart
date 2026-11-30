// ─────────────────────────────────────────────────────────────────────────────
// ConnectionInfo — Immutable snapshot of the server's current connection state.
// ─────────────────────────────────────────────────────────────────────────────

class ConnectionInfo {
  final String localIp;
  final int port;
  final bool isListening;
  final int connectedClients;
  final List<String> activeClients;

  // ─── Network discovery status ──────────────────────────────────────────
  final bool isBonjourAdvertised; // mDNS/Bonjour service is being advertised
  final String? bonjourServiceName; // Resolved service name (may be deduped)
  final bool isSnmpRunning; // SNMP responder is active

  const ConnectionInfo({
    this.localIp = '—',
    this.port = 9100,
    this.isListening = false,
    this.connectedClients = 0,
    this.activeClients = const [],
    this.isBonjourAdvertised = false,
    this.bonjourServiceName,
    this.isSnmpRunning = false,
  });

  ConnectionInfo copyWith({
    String? localIp,
    int? port,
    bool? isListening,
    int? connectedClients,
    List<String>? activeClients,
    bool? isBonjourAdvertised,
    String? Function()? bonjourServiceName,
    bool? isSnmpRunning,
  }) {
    return ConnectionInfo(
      localIp: localIp ?? this.localIp,
      port: port ?? this.port,
      isListening: isListening ?? this.isListening,
      connectedClients: connectedClients ?? this.connectedClients,
      activeClients: activeClients ?? this.activeClients,
      isBonjourAdvertised: isBonjourAdvertised ?? this.isBonjourAdvertised,
      bonjourServiceName: bonjourServiceName != null
          ? bonjourServiceName()
          : this.bonjourServiceName,
      isSnmpRunning: isSnmpRunning ?? this.isSnmpRunning,
    );
  }

  @override
  String toString() =>
      'ConnectionInfo($localIp:$port, listening=$isListening, '
      'clients=$connectedClients, bonjour=$isBonjourAdvertised, '
      'snmp=$isSnmpRunning)';
}
