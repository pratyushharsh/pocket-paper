import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';

// ─────────────────────────────────────────────────────────────────────────────
// BonjourAdvertiser — Advertises a virtual printer as a DNS-SD service via
// mDNS/Bonjour so POS systems and OS printer dialogs can auto-discover it.
//
// Service types advertised:
//   _pdl-datastream._tcp — Standard raw data stream (port 9100 printers)
//
// TXT record keys follow DNS-SD Printer Sub-Type conventions:
//   ty       — Human-readable printer model name
//   product  — Parenthesized product name
//   pdl      — Page description languages supported
//   note     — Free-text note
//   priority — Priority (lower = preferred)
// ─────────────────────────────────────────────────────────────────────────────

class BonjourAdvertiser {
  BonsoirBroadcast? _broadcast;
  bool _isAdvertising = false;

  /// The resolved service name (may be deduplicated by the OS).
  String? _resolvedName;

  bool get isAdvertising => _isAdvertising;
  String? get resolvedName => _resolvedName;

  /// Start advertising the printer as a DNS-SD service.
  ///
  /// [name] — Human-readable printer name (e.g., "Kitchen Printer")
  /// [port] — TCP port the printer listens on (e.g., 9100)
  /// [printerModel] — Model name to advertise (e.g., "TM-m30")
  Future<void> start({
    required String name,
    required int port,
    String printerModel = 'TM-m30',
    String serviceType = '_pdl-datastream._tcp',
  }) async {
    // Stop any existing broadcast first
    if (_isAdvertising) {
      await stop();
    }

    try {
      // Build TXT records based on service type
      final bool isIpp = serviceType == '_ipp._tcp';
      final attributes = isIpp
          ? {
              // AirPrint-required TXT records
              'txtvers': '1',
              'ty': 'Pocket Paper $printerModel',
              'product': '($printerModel)',
              'pdl': 'application/pdf,image/urf,image/jpeg',
              'rp': 'ipp/print',
              'note': 'Pocket Paper Virtual Printer',
              'priority': '50',
              'URF': 'W8,SRGB24,CP1,RS600,IS1-2,PQ3-4',
              'Color': 'T',
              'Duplex': 'F',
              'Copies': 'T',
              'Collate': 'F',
              'Staple': 'F',
              'Scan': 'F',
              'Fax': 'F',
              'printer-state': '3', // idle
              'printer-type': '0x80F05E', // capabilities bitmask
            }
          : {
              // Receipt printer TXT records
              'txtver': '1',
              'ty': printerModel,
              'product': '($printerModel)',
              'pdl': 'application/vnd.epson.escpos',
              'note': 'Pocket Paper Virtual Printer',
              'priority': '50',
            };

      // AirPrint requires the _universal subtype for iOS discovery.
      // Bonsoir uses comma-separated subtypes appended to the service type.
      final effectiveType = isIpp ? '_ipp._tcp,_universal' : serviceType;

      final service = BonsoirService(
        name: name,
        type: effectiveType,
        port: port,
        attributes: attributes,
      );

      _broadcast = BonsoirBroadcast(service: service);
      await _broadcast!.initialize();

      // Listen for broadcast events
      _broadcast!.eventStream?.listen((event) {
        switch (event) {
          case BonsoirBroadcastStartedEvent():
            debugPrint('📡 Bonjour: broadcast started — ${event.service.name}');
            _resolvedName = event.service.name;
          case BonsoirBroadcastNameAlreadyExistsEvent():
            debugPrint('📡 Bonjour: name conflict — ${event.service.name}');
          case BonsoirBroadcastStoppedEvent():
            debugPrint('📡 Bonjour: broadcast stopped');
          default:
            debugPrint('📡 Bonjour: unknown event — $event');
        }
      });

      await _broadcast!.start();
      _isAdvertising = true;
      _resolvedName = name;

      debugPrint('╔══════════════════════════════════════════════════════════');
      debugPrint('║ 📡 BONJOUR ADVERTISER');
      debugPrint('║ Service: $name');
      debugPrint('║ Type: $serviceType');
      debugPrint('║ Port: $port');
      debugPrint('║ Model: $printerModel');
      debugPrint('╚══════════════════════════════════════════════════════════');
    } catch (e) {
      debugPrint('📡 Bonjour advertisement failed: $e');
      _isAdvertising = false;
      _resolvedName = null;
      // Non-fatal — printer still works via direct IP connection
    }
  }

  /// Stop advertising the service.
  Future<void> stop() async {
    try {
      if (_broadcast != null && !_broadcast!.isStopped) {
        await _broadcast!.stop();
      }
    } catch (e) {
      debugPrint('📡 Bonjour stop error (non-fatal): $e');
    }
    _broadcast = null;
    _isAdvertising = false;
    _resolvedName = null;
    debugPrint('📡 Bonjour advertiser stopped');
  }
}
