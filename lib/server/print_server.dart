import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';

import '../decoder/esc_pos_decoder.dart';
import '../models/print_elements.dart';
import '../utils/network_utils.dart';
import 'bonjour_advertiser.dart';
import 'connection_info.dart';
import 'epson_udp_responder.dart';
import 'snmp_responder.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PrintServer — TCP ServerSocket manager that listens for incoming print jobs
// from POS clients. Accepts multiple simultaneous connections and queues the
// decoded output into a single stream of PrintElements.
//
// Also manages network discovery services:
//   • EPSON ENPC (UDP) — EPSON JPOS driver discovery
//   • mDNS/Bonjour (DNS-SD) — Zero-config printer discovery
//   • SNMP (UDP) — Printer MIB status responder
//
// Usage:
//   final server = PrintServer();
//   server.onElements = (elements) { ... };
//   server.onRawBytes = (bytes) { ... };
//   await server.start(9100);
// ─────────────────────────────────────────────────────────────────────────────

class PrintServer extends ChangeNotifier {
  ServerSocket? _serverSocket;
  late final EpsonUdpResponder _udpResponder;
  final BonjourAdvertiser _bonjourAdvertiser = BonjourAdvertiser();
  final SnmpResponder _snmpResponder = SnmpResponder();
  bool _isDisposed = false;

  // Maps each connected socket to its pre-captured "ip:port" string.
  // We cache the address at connect time because remoteAddress throws a
  // SocketException once the peer resets the connection (errno 54).
  final Map<Socket, String> _clients = {};

  /// Current connection state (exposed to UI).
  ConnectionInfo _connectionInfo = const ConnectionInfo();
  ConnectionInfo get connectionInfo => _connectionInfo;

  PrintServer({String printerModel = 'TM-m30'}) {
    _udpResponder = EpsonUdpResponder(printerModel: printerModel);
  }

  /// Callback invoked with decoded print elements.
  void Function(List<PrintElement> elements)? onElements;

  /// Callback invoked with raw bytes (for hex debug overlay).
  void Function(List<int> bytes)? onRawBytes;

  /// Whether the server is currently listening.
  bool get isListening => _connectionInfo.isListening;

  // ─── Start the TCP server (and optional discovery services) ───────────

  Future<void> start(
    int port, {
    int? udpPort,
    bool bonjourEnabled = false,
    String bonjourName = 'Pocket Paper',
    String bonjourServiceType = '_pdl-datastream._tcp',
    String printerModel = 'TM-m30',
    bool snmpEnabled = false,
    int? snmpPort,
  }) async {
    if (_serverSocket != null) {
      await stop(); // Stop existing server first
    }

    try {
      _serverSocket = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        port,
        shared: false,
      );

      final ip = await getDeviceIpAddress();
      _connectionInfo = _connectionInfo.copyWith(
        localIp: ip,
        port: port,
        isListening: true,
        connectedClients: 0,
      );
      notifyListeners();

      debugPrint('🖨️ PrintServer listening on $ip:$port');

      // Start EPSON UDP status responder if configured
      if (udpPort != null) {
        try {
          await _udpResponder.start(udpPort);
        } catch (e) {
          debugPrint('🖨️ UDP responder failed (non-fatal): $e');
          // UDP failure is non-fatal — TCP printing still works,
          // only EPSON JPOS status polling will be affected.
        }
      }

      // Start mDNS/Bonjour advertisement if enabled
      if (bonjourEnabled) {
        try {
          await _bonjourAdvertiser.start(
            name: bonjourName,
            port: port,
            printerModel: printerModel,
            serviceType: bonjourServiceType,
          );
          _updateConnectionInfo(
            isBonjourAdvertised: true,
            bonjourServiceName: () => _bonjourAdvertiser.resolvedName,
          );
        } catch (e) {
          debugPrint('🖨️ Bonjour advertisement failed (non-fatal): $e');
        }
      }

      // Start SNMP responder if enabled
      if (snmpEnabled && snmpPort != null) {
        try {
          _snmpResponder.printerName = bonjourName;
          _snmpResponder.printerModel = printerModel;
          await _snmpResponder.start(snmpPort);
          _updateConnectionInfo(isSnmpRunning: true);
        } catch (e) {
          debugPrint('🖨️ SNMP responder failed (non-fatal): $e');
        }
      }

      _serverSocket!.listen(
        _handleClient,
        onError: (error) {
          debugPrint('🖨️ Server error: $error');
          _updateConnectionInfo(isListening: false);
        },
        onDone: () {
          debugPrint('🖨️ Server socket closed');
          _updateConnectionInfo(isListening: false);
        },
      );
    } catch (e) {
      debugPrint('🖨️ Failed to start server: $e');
      _updateConnectionInfo(isListening: false);
      rethrow;
    }
  }

  // ─── Stop the TCP server ───────────────────────────────────────────────

  Future<void> stop() async {
    // Close all connected clients
    for (final client in _clients.keys) {
      try {
        await client.close();
      } catch (_) {}
    }
    _clients.clear();

    // Stop UDP responder
    await _udpResponder.stop();

    // Stop Bonjour advertiser
    await _bonjourAdvertiser.stop();

    // Stop SNMP responder
    await _snmpResponder.stop();

    // Close the server socket
    try {
      await _serverSocket?.close();
    } catch (_) {}
    _serverSocket = null;

    _connectionInfo = _connectionInfo.copyWith(
      isListening: false,
      connectedClients: 0,
      isBonjourAdvertised: false,
      bonjourServiceName: () => null,
      isSnmpRunning: false,
    );

    if (!_isDisposed) {
      notifyListeners();
    }

    debugPrint('🖨️ PrintServer stopped');
  }

  // ─── Handle an incoming client connection ──────────────────────────────

  void _handleClient(Socket client) {
    final address = '${client.remoteAddress.address}:${client.remotePort}';
    debugPrint('🖨️ Client connected: $address');

    // ── CRITICAL: Disable Nagle's algorithm ──────────────────────────────
    // The OPOS StatusThread sends tiny status probes (DLE EOT = 3 bytes)
    // and expects immediate responses (0x16 = 1 byte).  With Nagle enabled
    // the OS buffers these small writes for up to 200 ms, which is longer
    // than the JPOS layer's retry window → PowerState stays OFFLINE.
    client.setOption(SocketOption.tcpNoDelay, true);

    // Notify ENPC responder that this IP is now "holding" the printer
    _udpResponder.setHoldingIp(client.remoteAddress.address);

    _clients[client] = address;
    _updateConnectionInfo(
      connectedClients: _clients.length,
      activeClients: _clients.values.toList(),
    );

    // Emit a connection banner on the paper roll
    onElements?.call([
      ConnectionBannerElement(
        clientAddress: address,
        timestamp: DateTime.now(),
        isConnect: true,
      ),
    ]);

    // Create a per-connection decoder instance so simultaneous connections
    // don't corrupt each other's state.
    // The responseWriter callback enables the decoder to send status
    // responses back to the POS client (for DLE EOT, GS r, etc.).
    final decoder = EscPosDecoder(
      responseWriter: (bytes) {
        try {
          client.add(bytes);
          debugPrint(
            '🖨️ TCP ← [${bytes.length}B] '
            '${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}',
          );
        } catch (_) {
          // Socket may already be closed — ignore
        }
      },
    );

    client.listen(
      (List<int> data) {
        debugPrint(
          '🖨️ TCP → [${data.length}B] '
          '${data.take(32).map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}'
          '${data.length > 32 ? ' …' : ''}',
        );

        // Forward raw bytes to the debug overlay
        onRawBytes?.call(data);

        // Decode the bytes into print elements
        final elements = decoder.decode(Uint8List.fromList(data));
        if (elements.isNotEmpty) {
          onElements?.call(elements);
        }
      },
      onError: (error) {
        debugPrint('🖨️ Client error ($address): $error');
        _removeClient(client, address);
      },
      onDone: () {
        debugPrint('🖨️ Client disconnected: $address');
        _removeClient(client, address);
      },
      cancelOnError: false,
    );
  }

  // ─── Remove a disconnected client ──────────────────────────────────────

  void _removeClient(Socket client, String address) {
    // Use the pre-captured address string — never access remoteAddress here
    // because the socket may already be closed (e.g. errno 54 = reset by peer).
    _clients.remove(client);
    try {
      client.close();
    } catch (_) {}

    // Clear holding IP if no more clients
    if (_clients.isEmpty) {
      _udpResponder.setHoldingIp(null);
    }

    // Emit a disconnection banner on the paper roll
    onElements?.call([
      ConnectionBannerElement(
        clientAddress: address,
        timestamp: DateTime.now(),
        isConnect: false,
      ),
    ]);

    _updateConnectionInfo(
      connectedClients: _clients.length,
      activeClients: _clients.values.toList(),
    );
  }

  // ─── Update connection info and notify listeners ───────────────────────

  void _updateConnectionInfo({
    String? localIp,
    int? port,
    bool? isListening,
    int? connectedClients,
    List<String>? activeClients,
    bool? isBonjourAdvertised,
    String? Function()? bonjourServiceName,
    bool? isSnmpRunning,
  }) {
    _connectionInfo = _connectionInfo.copyWith(
      localIp: localIp,
      port: port,
      isListening: isListening,
      connectedClients: connectedClients,
      activeClients: activeClients,
      isBonjourAdvertised: isBonjourAdvertised,
      bonjourServiceName: bonjourServiceName,
      isSnmpRunning: isSnmpRunning,
    );

    if (!_isDisposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    stop();
    super.dispose();
  }
}
