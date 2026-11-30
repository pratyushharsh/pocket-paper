import 'dart:io';

import 'package:flutter/foundation.dart';

// ─────────────────────────────────────────────────────────────────────────────
// EpsonUdpResponder — ENPC protocol responder for EPSON OPOS/JPOS drivers.
//
// EPSON OPOS/JPOS drivers use a dual-channel architecture:
//   • TCP — ESC/POS print data (handled by PrintServer)
//   • UDP — ENPC (Epson Network Printer Control) status polling (here)
//
// ENPC packet format (BlackLotus Wireshark dissector + RE):
//   Bytes 0-4:   "EPSON" (ASCII magic)
//   Byte  5:     Type — 'Q'=query, 'q'=query response,
//                        'C'=command, 'c'=command response
//   Byte  6:     Device Type (usually 0x03)
//   Byte  7:     Device Number (usually 0x00)
//   Bytes 8-9:   Function number (2 bytes, big-endian)
//   Bytes 10-11: Result code (2 bytes, 0x0000=request/success,
//                0xFFFE=no device, 0xFFFF=not supported)
//   Bytes 12-13: Data length (2 bytes, big-endian)
//   Bytes 14+:   Data payload
//
// Known ENPC functions:
//   0x0000 — Basic Information / Device Name
//   0x0010 — Status (devType=0x03) / Network Info (devType=0x00)
//   0x0011 — Forced Transmission
//   0x0012 — Reset
//   0x0013 — Buffer Flash
//   0x0015 — Unknown Command 1
//   0x0016 — Connection Timeout Timer / Check
//   0x0017 — WHO_IS_HOLDING
//
// References:
//   https://wes4m.io/posts/epson_rev/
//   https://github.com/BlackLotus/epson-stuff/blob/master/enpc.lua
//   https://github.com/BlackLotus/epson-stuff/blob/master/epson.py
// ─────────────────────────────────────────────────────────────────────────────

class EpsonUdpResponder {
  RawDatagramSocket? _socket;
  bool _running = false;

  /// Printer model name to advertise.
  final String printerModel;

  /// MAC address bytes (6 bytes). Uses a fake default if not provided.
  final List<int> macAddress;

  /// Track which IP is currently "holding" the printer.
  String? _holdingIp;

  /// Cached local IP bytes (resolved at start time).
  List<int>? _resolvedLocalIp;

  bool get isRunning => _running;

  EpsonUdpResponder({this.printerModel = 'TM-m30', List<int>? macAddress})
    : macAddress = macAddress ?? [0x00, 0x11, 0x22, 0x33, 0x44, 0x55];

  /// Start listening on [port] for EPSON ENPC probes.
  Future<void> start(int port) async {
    if (_running) await stop();

    try {
      _socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
      _running = true;

      // Resolve our actual IP address for ENPC responses
      await _resolveLocalIp();

      debugPrint('╔══════════════════════════════════════════════════════════');
      debugPrint('║ 🖨️ EPSON ENPC RESPONDER');
      debugPrint('║ Bound to: ${_socket!.address.address}:${_socket!.port}');
      debugPrint('║ Model: $printerModel');
      debugPrint('║ MAC: ${_bytesToHex(macAddress)}');
      debugPrint('║ Local IP: ${_getLocalIpBytes().join(".")}');
      debugPrint('╚══════════════════════════════════════════════════════════');

      _socket!.listen(
        (RawSocketEvent event) {
          if (event == RawSocketEvent.read) {
            final datagram = _socket!.receive();
            if (datagram != null) {
              _handlePacket(datagram);
            }
          }
        },
        onError: (error) {
          debugPrint('🖨️ ENPC ERROR: $error');
        },
        onDone: () {
          debugPrint('🖨️ ENPC socket CLOSED');
          _running = false;
        },
      );
    } catch (e) {
      debugPrint('🖨️ ENPC BIND FAILED on port $port: $e');
      _running = false;
      rethrow;
    }
  }

  /// Stop the ENPC responder.
  Future<void> stop() async {
    _socket?.close();
    _socket = null;
    _running = false;
    debugPrint('🖨️ EPSON ENPC responder stopped');
  }

  /// Called when a TCP connection is established to track the holding IP.
  void setHoldingIp(String? ip) {
    _holdingIp = ip;
    debugPrint('🖨️ ENPC holding IP set to: ${ip ?? "none"}');
  }

  // ─── ENPC constants ────────────────────────────────────────────────────

  static const _enpcMagic = [0x45, 0x50, 0x53, 0x4F, 0x4E]; // "EPSON"
  // Header: EPSON(5) + Type(1) + DevType(1) + DevNum(1) +
  //         Function(2) + Result(2) + DataLen(2) = 14 bytes
  static const _headerLen = 14;

  // ─── Packet handling ───────────────────────────────────────────────────

  void _handlePacket(Datagram datagram) {
    final data = datagram.data;
    final from = '${datagram.address.address}:${datagram.port}';

    debugPrint('╔══════════════════════════════════════════════════════════');
    debugPrint('║ 🖨️ ENPC PACKET from $from (${data.length} bytes)');
    debugPrint('║ Hex: ${_bytesToHex(data)}');

    final response = _buildEnpcResponse(data, datagram.address);

    if (response != null) {
      final sent = _socket?.send(response, datagram.address, datagram.port);
      debugPrint('║ → Sent $sent bytes: ${_bytesToHex(response)}');
    } else {
      debugPrint('║ → No response (unrecognized packet)');
    }
    debugPrint('╚══════════════════════════════════════════════════════════');
  }

  // ─── ENPC response builder ─────────────────────────────────────────────

  List<int>? _buildEnpcResponse(Uint8List request, InternetAddress sender) {
    if (request.length < _headerLen) {
      debugPrint('║ ⚠ Packet too short for ENPC header');
      return _makeEnpcPacket('q', 0x03, 0x00, 0x0000, []);
    }

    // Verify "EPSON" magic
    for (var i = 0; i < 5; i++) {
      if (request[i] != _enpcMagic[i]) {
        debugPrint('║ ⚠ Not an ENPC packet (no EPSON magic)');
        return _makeEnpcPacket('q', 0x03, 0x00, 0x0000, []);
      }
    }

    // Parse header fields (2-byte fields per BlackLotus dissector)
    final type = String.fromCharCode(request[5]);
    final devType = request[6];
    final devNum = request[7];
    final funcNum = (request[8] << 8) | request[9];
    final resultCode = (request[10] << 8) | request[11];
    final dataLen = (request[12] << 8) | request[13];

    debugPrint(
      '║ Type: $type  Dev: $devType/$devNum  '
      'Func: 0x${funcNum.toRadixString(16).padLeft(4, '0')}  '
      'Result: $resultCode  DataLen: $dataLen',
    );

    // Determine response type: Q→q, C→c
    final responseType = type == 'Q'
        ? 'q'
        : type == 'C'
        ? 'c'
        : 'q';

    // Route by function number
    switch (funcNum) {
      case 0x0000: // Basic Information / Device Name
        if (devType == 0x00) {
          return _respondDiscoverBroadcast(responseType, devType, devNum);
        }
        return _respondDeviceName(responseType, devType, devNum);

      case 0x0010: // Status or Network Info
        if (devType == 0x00) {
          return _respondDiscoverInfo(responseType, devType, devNum);
        }
        return _respondDiscoverStatus(responseType, devType, devNum);

      case 0x0015: // Unknown Command 1
        debugPrint('║ → COMMAND 0x0015: acknowledge');
        return _makeEnpcPacket(responseType, devType, devNum, funcNum, []);

      case 0x0016: // Connection Check / Clearing Timeout Timer
        debugPrint('║ → COMMAND 0x0016: connection check OK');
        return _makeEnpcPacket(responseType, devType, devNum, funcNum, []);

      case 0x0017: // WHO_IS_HOLDING
        return _respondWhoIsHolding(responseType, devType, devNum, sender);

      default:
        debugPrint(
          '║ Unknown function 0x${funcNum.toRadixString(16)} — sending OK',
        );
        return _makeEnpcPacket(responseType, devType, devNum, funcNum, []);
    }
  }

  // ─── Function-specific responses ───────────────────────────────────────

  /// WHO_IS_HOLDING (func 0x0017)
  List<int> _respondWhoIsHolding(
    String type,
    int devType,
    int devNum,
    InternetAddress sender,
  ) {
    List<int> holdingIpBytes;
    if (_holdingIp != null) {
      holdingIpBytes = InternetAddress(_holdingIp!).rawAddress.toList();
    } else {
      holdingIpBytes = [0x00, 0x00, 0x00, 0x00]; // no one holding
    }
    debugPrint('║ → WHO_IS_HOLDING: ${_bytesToHex(holdingIpBytes)}');
    return _makeEnpcPacket(type, devType, devNum, 0x0017, holdingIpBytes);
  }

  /// DISCOVER_DEVICE_NAME (devType=0x03, func 0x0000)
  List<int> _respondDeviceName(String type, int devType, int devNum) {
    // From real TM-m30: 00 05 01 02 01 + model name + zero-pad to 0x85
    final payload = <int>[0x00, 0x05, 0x01, 0x02, 0x01];
    payload.addAll(printerModel.codeUnits);
    while (payload.length < 0x85) {
      payload.add(0x00);
    }
    debugPrint('║ → DISCOVER_DEVICE_NAME: $printerModel');
    return _makeEnpcPacket(type, devType, devNum, 0x0000, payload);
  }

  /// DISCOVER_INFO / network info (devType=0x00, func 0x0010)
  List<int> _respondDiscoverInfo(String type, int devType, int devNum) {
    // From real TM-m30: 01 [MAC 6B] 00 04 [IP 4B] [MASK 4B] [GW 4B] 80 7C
    final localIp = _getLocalIpBytes();
    final netmask = [0xFF, 0xFF, 0xFF, 0x00];
    final gateway = [localIp[0], localIp[1], localIp[2], 0x01];

    final payload = <int>[
      0x01,
      ...macAddress,
      0x00,
      0x04,
      ...localIp,
      ...netmask,
      ...gateway,
      0x80,
      0x7C,
    ];
    debugPrint('║ → DISCOVER_INFO: IP=${localIp.join(".")}');
    return _makeEnpcPacket(type, devType, devNum, 0x0010, payload);
  }

  /// DISCOVER_STATUS (devType=0x03, func 0x0010)
  List<int> _respondDiscoverStatus(String type, int devType, int devNum) {
    // From real TM-m30: 0e 14 00 00 0f ff ff ff ff 39 41 40 00
    final payload = <int>[
      0x0E,
      0x14,
      0x00,
      0x00,
      0x0F,
      0xFF,
      0xFF,
      0xFF,
      0xFF,
      0x39,
      0x41,
      0x40,
      0x00,
    ];
    debugPrint('║ → DISCOVER_STATUS: healthy');
    return _makeEnpcPacket(type, devType, devNum, 0x0010, payload);
  }

  /// DISCOVER_INFO_BROADCAST (devType=0x00, func 0x0000)
  List<int> _respondDiscoverBroadcast(String type, int devType, int devNum) {
    // From real TM-m30: UB-E prefix + interface ID + flags + MAC
    final payload = <int>[
      0x55, 0x42, 0x2D, 0x45, // "UB-E"
      ...List.filled(16, 0x00),
      0x00, 0x01, 0xFF, 0xFF,
      0x15, 0x00, 0x02, 0x00,
      ...macAddress,
      0x00, 0x00, 0x00, 0x01,
      0x00, 0x00, 0x00, 0x01,
    ];
    debugPrint('║ → DISCOVER_INFO_BROADCAST');
    return _makeEnpcPacket(type, devType, devNum, 0x0000, payload);
  }

  // ─── Packet builder ────────────────────────────────────────────────────

  /// Build a valid ENPC response packet with the correct 2-byte field structure.
  List<int> _makeEnpcPacket(
    String type,
    int devType,
    int devNum,
    int funcNum,
    List<int> data,
  ) {
    return <int>[
      ..._enpcMagic, // "EPSON" (5 bytes)
      type.codeUnitAt(0), // response type (1 byte)
      devType, // device type (1 byte)
      devNum, // device number (1 byte)
      (funcNum >> 8) & 0xFF, // function high byte
      funcNum & 0xFF, // function low byte
      0x00, 0x00, // result code = 0 (success)
      (data.length >> 8) & 0xFF, // data length high byte
      data.length & 0xFF, // data length low byte
      ...data, // payload
    ];
  }

  // ─── Helpers ───────────────────────────────────────────────────────────

  /// Get local IP as 4 bytes.
  List<int> _getLocalIpBytes() => _resolvedLocalIp ?? [0, 0, 0, 0];

  /// Resolve actual local IP from network interfaces.
  /// Prefers Tailscale (100.x.x.x), falls back to first non-loopback IPv4.
  Future<void> _resolveLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list();
      // Prefer Tailscale interface (100.x.x.x)
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (addr.type == InternetAddressType.IPv4 &&
              addr.rawAddress[0] == 100) {
            _resolvedLocalIp = addr.rawAddress.toList();
            debugPrint('🖨️ ENPC local IP (Tailscale): ${addr.address}');
            return;
          }
        }
      }
      // Fallback: first non-loopback IPv4
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
            _resolvedLocalIp = addr.rawAddress.toList();
            debugPrint('🖨️ ENPC local IP: ${addr.address}');
            return;
          }
        }
      }
    } catch (e) {
      debugPrint('🖨️ ENPC IP resolution failed: $e');
    }
  }

  String _bytesToHex(List<int> bytes) {
    return bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
  }
}
