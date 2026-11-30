import 'dart:io';

import 'package:flutter/foundation.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SnmpResponder — Minimal SNMP v1/v2c agent that responds to GET/GETNEXT
// requests on standard Printer MIB OIDs. This makes the virtual printer
// discoverable by POS administration tools (EpsonNet Config, etc.) and
// enterprise monitoring systems that probe printers via SNMP.
//
// Implements just enough ASN.1/BER decoding to parse SNMP GET requests and
// produce valid GET-RESPONSE packets. Only supports the community string
// "public" for read-only access.
//
// Supported OIDs (Printer MIB / Host Resources MIB):
//   1.3.6.1.2.1.1.1.0       — sysDescr
//   1.3.6.1.2.1.1.5.0       — sysName
//   1.3.6.1.2.1.25.3.2.1.3.1 — hrDeviceDescr
//   1.3.6.1.2.1.25.3.5.1.1.1 — hrPrinterStatus (idle=3)
//   1.3.6.1.2.1.25.3.5.1.2.1 — hrPrinterDetectedErrorState
//   1.3.6.1.2.1.43.5.1.1.1.1 — prtGeneralSerialNumber
//   1.3.6.1.2.1.43.16.5.1.2.1.1 — prtConsoleDisplayBufferText
// ─────────────────────────────────────────────────────────────────────────────

class SnmpResponder {
  RawDatagramSocket? _socket;
  bool _running = false;

  /// Printer identity — used in SNMP responses.
  String printerName;
  String printerModel;
  String serialNumber;

  bool get isRunning => _running;

  SnmpResponder({
    this.printerName = 'Pocket Paper',
    this.printerModel = 'TM-m30',
    this.serialNumber = 'VP-00001',
  });

  /// OID → value mapping (rebuilt when config changes).
  late Map<String, _SnmpValue> _oidMap;
  late List<String> _sortedOids;

  void _buildOidMap() {
    _oidMap = {
      '1.3.6.1.2.1.1.1.0': _SnmpValue.string(
        'Pocket Paper Virtual Printer ($printerModel)',
      ),
      '1.3.6.1.2.1.1.5.0': _SnmpValue.string(printerName),
      '1.3.6.1.2.1.25.3.2.1.3.1': _SnmpValue.string(printerModel),
      '1.3.6.1.2.1.25.3.5.1.1.1': _SnmpValue.integer(3), // idle
      '1.3.6.1.2.1.25.3.5.1.2.1': _SnmpValue.octetString([0x00]), // no error
      '1.3.6.1.2.1.43.5.1.1.1.1': _SnmpValue.string(serialNumber),
      '1.3.6.1.2.1.43.16.5.1.2.1.1': _SnmpValue.string('READY'),
    };
    _sortedOids = _oidMap.keys.toList()..sort(_compareOids);
  }

  /// Start the SNMP responder on [port].
  Future<void> start(int port) async {
    if (_running) await stop();
    _buildOidMap();

    try {
      _socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
      _running = true;

      debugPrint('╔══════════════════════════════════════════════════════════');
      debugPrint('║ 📊 SNMP RESPONDER');
      debugPrint('║ Bound to: ${_socket!.address.address}:${_socket!.port}');
      debugPrint('║ Model: $printerModel');
      debugPrint('║ OIDs: ${_oidMap.length}');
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
          debugPrint('📊 SNMP ERROR: $error');
        },
        onDone: () {
          debugPrint('📊 SNMP socket CLOSED');
          _running = false;
        },
      );
    } catch (e) {
      debugPrint('📊 SNMP BIND FAILED on port $port: $e');
      _running = false;
      rethrow;
    }
  }

  /// Stop the SNMP responder.
  Future<void> stop() async {
    _socket?.close();
    _socket = null;
    _running = false;
    debugPrint('📊 SNMP responder stopped');
  }

  // ─── Packet handling ───────────────────────────────────────────────────

  void _handlePacket(Datagram datagram) {
    try {
      final request = datagram.data;
      final response = _processSnmpPacket(Uint8List.fromList(request));

      if (response != null) {
        final sent = _socket?.send(response, datagram.address, datagram.port);
        debugPrint(
          '📊 SNMP ← [${sent}B] to '
          '${datagram.address.address}:${datagram.port}',
        );
      }
    } catch (e) {
      debugPrint('📊 SNMP packet error: $e');
    }
  }

  // ─── SNMP packet processing ────────────────────────────────────────────

  Uint8List? _processSnmpPacket(Uint8List data) {
    // Minimal ASN.1/BER parser for SNMP v1/v2c GET/GETNEXT
    int pos = 0;

    // 1. Outer SEQUENCE
    if (data[pos] != 0x30) return null;
    pos++;
    final (outerLen, outerLenBytes) = _decodeLength(data, pos);
    pos += outerLenBytes;
    if (outerLen <= 0) return null;

    // 2. Version (INTEGER)
    if (data[pos] != 0x02) return null;
    pos++;
    final versionLen = data[pos];
    pos++;
    final version = data[pos]; // 0 = v1, 1 = v2c
    pos += versionLen;

    // 3. Community string (OCTET STRING)
    if (data[pos] != 0x04) return null;
    pos++;
    final communityLen = data[pos];
    pos++;
    final community = String.fromCharCodes(
      data.sublist(pos, pos + communityLen),
    );
    pos += communityLen;

    // Only accept "public" community
    if (community != 'public') return null;

    // 4. PDU (GetRequest = 0xA0, GetNextRequest = 0xA1)
    final pduType = data[pos];
    if (pduType != 0xA0 && pduType != 0xA1) return null;
    final isGetNext = pduType == 0xA1;
    pos++;
    final (_, pduLenBytes) = _decodeLength(data, pos);
    pos += pduLenBytes;

    // 5. Request ID (INTEGER)
    if (data[pos] != 0x02) return null;
    pos++;
    final requestIdLen = data[pos];
    pos++;
    final requestId = data.sublist(pos, pos + requestIdLen);
    pos += requestIdLen;

    // 6. Error status (INTEGER) — skip
    pos += 3; // 0x02 0x01 0x00

    // 7. Error index (INTEGER) — skip
    pos += 3; // 0x02 0x01 0x00

    // 8. Varbind list (SEQUENCE)
    if (data[pos] != 0x30) return null;
    pos++;
    final (_, varbindListLenBytes) = _decodeLength(data, pos);
    pos += varbindListLenBytes;

    // 9. Parse first varbind (SEQUENCE)
    if (data[pos] != 0x30) return null;
    pos++;
    final (_, varbindLenBytes) = _decodeLength(data, pos);
    pos += varbindLenBytes;

    // 10. OID
    if (data[pos] != 0x06) return null;
    pos++;
    final oidLen = data[pos];
    pos++;
    final oidBytes = data.sublist(pos, pos + oidLen);
    final oid = _decodeOid(oidBytes);

    debugPrint('📊 SNMP → ${isGetNext ? "GETNEXT" : "GET"} $oid');

    // Look up the value
    String? responseOid;
    _SnmpValue? responseValue;

    if (isGetNext) {
      // Find the next OID after the requested one
      for (final candidate in _sortedOids) {
        if (_compareOids(candidate, oid) > 0) {
          responseOid = candidate;
          responseValue = _oidMap[candidate];
          break;
        }
      }
    } else {
      responseOid = oid;
      responseValue = _oidMap[oid];
    }

    // Build response
    if (responseOid == null || responseValue == null) {
      // OID not found — return noSuchName error
      return _buildErrorResponse(version, community, requestId, 2, 1);
    }

    debugPrint('📊 SNMP ← $responseOid = ${responseValue.displayValue}');
    return _buildGetResponse(
      version,
      community,
      requestId,
      responseOid,
      responseValue,
    );
  }

  // ─── SNMP response builders ────────────────────────────────────────────

  Uint8List _buildGetResponse(
    int version,
    String community,
    Uint8List requestId,
    String oid,
    _SnmpValue value,
  ) {
    final oidEncoded = _encodeOid(oid);
    final valueEncoded = value.encode();

    // Varbind: SEQUENCE { OID, Value }
    final varbind = _wrapSequence([_wrapTag(0x06, oidEncoded), valueEncoded]);

    // Varbind list: SEQUENCE { varbind }
    final varbindList = _wrapSequence([varbind]);

    // PDU: GetResponse (0xA2)
    final pdu = _wrapTag(0xA2, [
      ..._wrapTag(0x02, requestId), // request-id
      ..._wrapTag(0x02, [0x00]), // error-status: noError
      ..._wrapTag(0x02, [0x00]), // error-index: 0
      ...varbindList,
    ]);

    // Message: SEQUENCE { version, community, pdu }
    final message = _wrapSequence([
      _wrapTag(0x02, [version]), // version
      _wrapTag(0x04, community.codeUnits), // community
      pdu,
    ]);

    return Uint8List.fromList(message);
  }

  Uint8List _buildErrorResponse(
    int version,
    String community,
    Uint8List requestId,
    int errorStatus,
    int errorIndex,
  ) {
    final pdu = _wrapTag(0xA2, [
      ..._wrapTag(0x02, requestId),
      ..._wrapTag(0x02, [errorStatus]),
      ..._wrapTag(0x02, [errorIndex]),
      ..._wrapSequence([_wrapSequence([])]), // empty varbind list
    ]);

    final message = _wrapSequence([
      _wrapTag(0x02, [version]),
      _wrapTag(0x04, community.codeUnits),
      pdu,
    ]);

    return Uint8List.fromList(message);
  }

  // ─── ASN.1/BER encoding helpers ────────────────────────────────────────

  List<int> _wrapTag(int tag, List<int> content) {
    return [tag, ..._encodeLength(content.length), ...content];
  }

  List<int> _wrapSequence(List<List<int>> items) {
    final content = items.expand((e) => e).toList();
    return [0x30, ..._encodeLength(content.length), ...content];
  }

  List<int> _encodeLength(int length) {
    if (length < 0x80) {
      return [length];
    } else if (length <= 0xFF) {
      return [0x81, length];
    } else {
      return [0x82, (length >> 8) & 0xFF, length & 0xFF];
    }
  }

  (int, int) _decodeLength(Uint8List data, int pos) {
    if (data[pos] < 0x80) {
      return (data[pos], 1);
    } else if (data[pos] == 0x81) {
      return (data[pos + 1], 2);
    } else if (data[pos] == 0x82) {
      return ((data[pos + 1] << 8) | data[pos + 2], 3);
    }
    return (0, 1);
  }

  // ─── OID encoding/decoding ─────────────────────────────────────────────

  List<int> _encodeOid(String oid) {
    final parts = oid.split('.').map(int.parse).toList();
    final bytes = <int>[];

    // First two components are encoded as (first * 40 + second)
    if (parts.length >= 2) {
      bytes.add(parts[0] * 40 + parts[1]);
    }

    for (var i = 2; i < parts.length; i++) {
      bytes.addAll(_encodeOidComponent(parts[i]));
    }

    return bytes;
  }

  List<int> _encodeOidComponent(int value) {
    if (value < 0x80) return [value];

    final bytes = <int>[];
    var v = value;
    bytes.add(v & 0x7F);
    v >>= 7;
    while (v > 0) {
      bytes.add((v & 0x7F) | 0x80);
      v >>= 7;
    }
    return bytes.reversed.toList();
  }

  String _decodeOid(Uint8List bytes) {
    if (bytes.isEmpty) return '';

    final parts = <int>[];
    // First byte encodes first two components
    parts.add(bytes[0] ~/ 40);
    parts.add(bytes[0] % 40);

    var i = 1;
    while (i < bytes.length) {
      var value = 0;
      while (i < bytes.length) {
        value = (value << 7) | (bytes[i] & 0x7F);
        if (bytes[i] & 0x80 == 0) {
          i++;
          break;
        }
        i++;
      }
      parts.add(value);
    }

    return parts.join('.');
  }

  /// Lexicographic OID comparison for GETNEXT ordering.
  int _compareOids(String a, String b) {
    final aParts = a.split('.').map(int.parse).toList();
    final bParts = b.split('.').map(int.parse).toList();
    final len = aParts.length < bParts.length ? aParts.length : bParts.length;
    for (var i = 0; i < len; i++) {
      if (aParts[i] != bParts[i]) return aParts[i].compareTo(bParts[i]);
    }
    return aParts.length.compareTo(bParts.length);
  }
}

// ─── SNMP value types ────────────────────────────────────────────────────────

enum _SnmpType { integer, octetString }

class _SnmpValue {
  final _SnmpType type;
  final int? intValue;
  final List<int>? bytesValue;

  const _SnmpValue._(this.type, this.intValue, this.bytesValue);

  factory _SnmpValue.integer(int value) =>
      _SnmpValue._(_SnmpType.integer, value, null);

  factory _SnmpValue.string(String value) =>
      _SnmpValue._(_SnmpType.octetString, null, value.codeUnits);

  factory _SnmpValue.octetString(List<int> bytes) =>
      _SnmpValue._(_SnmpType.octetString, null, bytes);

  List<int> encode() {
    switch (type) {
      case _SnmpType.integer:
        final v = intValue!;
        if (v < 0x80) {
          return [0x02, 0x01, v];
        } else if (v < 0x8000) {
          return [0x02, 0x02, (v >> 8) & 0xFF, v & 0xFF];
        } else {
          return [
            0x02,
            0x04,
            (v >> 24) & 0xFF,
            (v >> 16) & 0xFF,
            (v >> 8) & 0xFF,
            v & 0xFF,
          ];
        }
      case _SnmpType.octetString:
        final data = bytesValue!;
        return [0x04, data.length, ...data];
    }
  }

  String get displayValue {
    switch (type) {
      case _SnmpType.integer:
        return intValue.toString();
      case _SnmpType.octetString:
        return String.fromCharCodes(bytesValue!);
    }
  }
}
