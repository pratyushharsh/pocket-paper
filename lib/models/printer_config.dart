import 'dart:ui' show Color;

import 'package:flutter/material.dart' show IconData, Icons;

// ─────────────────────────────────────────────────────────────────────────────
// PrinterType — Distinguishes receipt (ESC/POS) from page (A4/laser) printers.
// ─────────────────────────────────────────────────────────────────────────────

enum PrinterType {
  receipt,
  laser;

  String get label => switch (this) {
    receipt => 'Receipt Printer',
    laser => 'Laser / A4 Printer',
  };

  String get description => switch (this) {
    receipt => 'ESC/POS thermal receipt printer',
    laser => 'Network page printer (PDF / IPP)',
  };

  IconData get icon => switch (this) {
    receipt => Icons.receipt_long_rounded,
    laser => Icons.description_rounded,
  };

  /// Default TCP port for this printer type.
  int get defaultPort => switch (this) {
    receipt => 9100,
    laser => 6631, // IPP (unprivileged; standard 631 requires root)
  };

  /// DNS-SD service type for Bonjour advertisement.
  String get bonjourServiceType => switch (this) {
    receipt => '_pdl-datastream._tcp',
    laser => '_ipp._tcp',
  };

  /// Available models for this printer type.
  List<String> get models => switch (this) {
    receipt => kReceiptPrinterModels,
    laser => kLaserPrinterModels,
  };

  /// JSON key for serialization.
  String get jsonValue => name;

  static PrinterType fromJson(String? value) => switch (value) {
    'laser' => PrinterType.laser,
    _ => PrinterType.receipt,
  };
}

/// Receipt printer models (EPSON TM series).
const List<String> kReceiptPrinterModels = [
  'TM-m30',
  'TM-m30II',
  'TM-m30III',
  'TM-T20III',
  'TM-T88VI',
  'TM-T88VII',
  'TM-L90II',
  'TM-U220',
  'TM-H6000V',
  'TM-m50',
  'TM-P20II',
  'TM-P80II',
];

/// Laser / A4 printer models.
const List<String> kLaserPrinterModels = [
  'Generic PDF Printer',
  'HP LaserJet Pro',
  'Brother HL-L2350DW',
  'Canon imageCLASS',
  'Xerox B210',
  'Lexmark B2236dw',
  'Samsung Xpress',
  'Ricoh SP 230DNw',
];

// ─────────────────────────────────────────────────────────────────────────────
// PrinterConfig — Immutable configuration for a single virtual printer.
// Stored as JSON on disk so printers survive app restarts.
// ─────────────────────────────────────────────────────────────────────────────

class PrinterConfig {
  final String id;
  final String name;
  final int port;
  final PrinterType printerType; // receipt or laser
  final int? udpPort; // EPSON JPOS UDP status port (null = disabled)
  final int colorValue; // Stored as int, reconstructed as Color

  // ─── Network discovery ──────────────────────────────────────────────────
  final bool bonjourEnabled; // Advertise via mDNS/Bonjour (DNS-SD)
  final bool snmpEnabled; // Run SNMP status responder
  final int? snmpPort; // SNMP UDP port (default: 10161)
  final String printerModel; // Advertised model name

  const PrinterConfig({
    required this.id,
    required this.name,
    required this.port,
    this.printerType = PrinterType.receipt,
    this.udpPort,
    required this.colorValue,
    this.bonjourEnabled = true,
    this.snmpEnabled = false,
    this.snmpPort,
    this.printerModel = 'TM-m30',
  });

  Color get color => Color(colorValue);

  PrinterConfig copyWith({
    String? id,
    String? name,
    int? port,
    PrinterType? printerType,
    int? Function()? udpPort,
    int? colorValue,
    bool? bonjourEnabled,
    bool? snmpEnabled,
    int? Function()? snmpPort,
    String? printerModel,
  }) {
    return PrinterConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      port: port ?? this.port,
      printerType: printerType ?? this.printerType,
      udpPort: udpPort != null ? udpPort() : this.udpPort,
      colorValue: colorValue ?? this.colorValue,
      bonjourEnabled: bonjourEnabled ?? this.bonjourEnabled,
      snmpEnabled: snmpEnabled ?? this.snmpEnabled,
      snmpPort: snmpPort != null ? snmpPort() : this.snmpPort,
      printerModel: printerModel ?? this.printerModel,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'port': port,
    'printerType': printerType.jsonValue,
    if (udpPort != null) 'udpPort': udpPort,
    'colorValue': colorValue,
    'bonjourEnabled': bonjourEnabled,
    'snmpEnabled': snmpEnabled,
    if (snmpPort != null) 'snmpPort': snmpPort,
    'printerModel': printerModel,
  };

  factory PrinterConfig.fromJson(Map<String, dynamic> json) => PrinterConfig(
    id: json['id'] as String,
    name: json['name'] as String,
    port: json['port'] as int,
    printerType: PrinterType.fromJson(json['printerType'] as String?),
    udpPort: json['udpPort'] as int?,
    colorValue: json['colorValue'] as int,
    bonjourEnabled: json['bonjourEnabled'] as bool? ?? true,
    snmpEnabled: json['snmpEnabled'] as bool? ?? false,
    snmpPort: json['snmpPort'] as int?,
    printerModel: json['printerModel'] as String? ?? 'TM-m30',
  );

  @override
  String toString() => 'PrinterConfig($name, :$port)';
}

/// Preset accent colors available when creating a printer.
const List<int> kPrinterColorPresets = [
  0xFFFFC107, // Amber
  0xFF00BFA6, // Teal
  0xFFEF5350, // Red
  0xFF42A5F5, // Blue
  0xFFAB47BC, // Purple
  0xFF66BB6A, // Green
  0xFFFF7043, // Deep Orange
  0xFF26C6DA, // Cyan
];
