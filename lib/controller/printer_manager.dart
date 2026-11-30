import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/printer_config.dart';
import '../server/print_server.dart';
import 'print_job_controller.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PocketPaperInstance — Groups a single printer's config, TCP server, and
// job controller. Each instance is completely independent.
// ─────────────────────────────────────────────────────────────────────────────

class PocketPaperInstance {
  final PrinterConfig config;
  final PrintServer server;
  final PrintJobController controller;

  PocketPaperInstance({
    required this.config,
    required this.server,
    required this.controller,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// PrinterManager — Top-level ChangeNotifier that owns all virtual printer
// instances. Handles CRUD, server lifecycle, and JSON persistence.
//
// Usage:
//   final manager = PrinterManager();
//   // Printers auto-load from disk in the constructor.
// ─────────────────────────────────────────────────────────────────────────────

class PrinterManager extends ChangeNotifier {
  final List<PocketPaperInstance> _instances = [];

  List<PocketPaperInstance> get instances => List.unmodifiable(_instances);

  bool _isLoaded = false;
  bool get isLoaded => _isLoaded;

  PrinterManager() {
    _loadFromDisk();
  }

  // ─── Add a new printer ──────────────────────────────────────────────────

  Future<void> addPrinter(PrinterConfig config) async {
    final instance = _createInstance(config);
    _instances.add(instance);
    notifyListeners();
    await _saveToDisk();
    await _startInstance(instance);
  }

  // ─── Remove a printer by id ────────────────────────────────────────────

  Future<void> removePrinter(String id) async {
    final idx = _instances.indexWhere((i) => i.config.id == id);
    if (idx == -1) return;

    final instance = _instances[idx];
    await instance.server.stop();
    instance.server.dispose();
    instance.controller.dispose();

    _instances.removeAt(idx);
    notifyListeners();
    await _saveToDisk();
  }

  // ─── Update an existing printer ────────────────────────────────────────

  Future<void> updatePrinter(PrinterConfig updated) async {
    final idx = _instances.indexWhere((i) => i.config.id == updated.id);
    if (idx == -1) return;

    final old = _instances[idx];
    final portChanged = old.config.port != updated.port;

    // Stop the old server if port changes
    if (portChanged) {
      await old.server.stop();
    }
    old.server.dispose();
    old.controller.dispose();

    final newInstance = _createInstance(updated);
    _instances[idx] = newInstance;
    notifyListeners();
    await _saveToDisk();
    await _startInstance(newInstance);
  }

  // ─── Start all instances (called after load) ────────────────────────────

  Future<void> _startAllInstances() async {
    for (final instance in _instances) {
      await _startInstance(instance);
    }
  }

  Future<void> _startInstance(PocketPaperInstance instance) async {
    instance.server.onElements = instance.controller.addElements;
    instance.server.onRawBytes = instance.controller.addRawBytes;
    try {
      await instance.server.start(
        instance.config.port,
        udpPort: instance.config.udpPort,
        bonjourEnabled: instance.config.bonjourEnabled,
        bonjourName: instance.config.name,
        bonjourServiceType: instance.config.printerType.bonjourServiceType,
        printerModel: instance.config.printerModel,
        snmpEnabled: instance.config.snmpEnabled,
        snmpPort: instance.config.snmpPort,
      );
    } catch (e) {
      debugPrint('🖨️ Failed to start ${instance.config.name}: $e');
    }
  }

  // ─── Factory: build a PocketPaperInstance from a config ─────────────

  PocketPaperInstance _createInstance(PrinterConfig config) {
    return PocketPaperInstance(
      config: config,
      server: PrintServer(),
      controller: PrintJobController(),
    );
  }

  // ─── Disk persistence ───────────────────────────────────────────────────

  Future<File> _configFile() async {
    final dir = await getApplicationSupportDirectory();
    final folder = Directory('${dir.path}/pocket_paper');
    if (!folder.existsSync()) {
      folder.createSync(recursive: true);
    }
    return File('${folder.path}/printers.json');
  }

  Future<void> _loadFromDisk() async {
    try {
      final file = await _configFile();
      if (!file.existsSync()) {
        // First launch — seed a default printer
        await _seedDefaults();
        return;
      }

      final json = jsonDecode(file.readAsStringSync());
      final configs = (json as List<dynamic>)
          .map((e) => PrinterConfig.fromJson(e as Map<String, dynamic>))
          .toList();

      if (configs.isEmpty) {
        await _seedDefaults();
        return;
      }

      for (final config in configs) {
        _instances.add(_createInstance(config));
      }

      _isLoaded = true;
      notifyListeners();

      await _startAllInstances();
    } catch (e) {
      debugPrint('🖨️ Failed to load printer configs: $e');
      await _seedDefaults();
    }
  }

  Future<void> _seedDefaults() async {
    const defaultConfig = PrinterConfig(
      id: 'default-printer-1',
      name: 'Printer 1',
      port: 9100,
      colorValue: 0xFFFFC107, // Amber
    );
    _instances.add(_createInstance(defaultConfig));
    _isLoaded = true;
    notifyListeners();
    await _saveToDisk();
    await _startAllInstances();
  }

  Future<void> _saveToDisk() async {
    try {
      final file = await _configFile();
      final json = _instances.map((i) => i.config.toJson()).toList();
      file.writeAsStringSync(jsonEncode(json));
    } catch (e) {
      debugPrint('🖨️ Failed to save printer configs: $e');
    }
  }

  // ─── Helpers ────────────────────────────────────────────────────────────

  /// Returns true if the given port is already in use by another printer.
  bool isPortInUse(int port, {String? excludeId}) {
    return _instances.any(
      (i) => i.config.port == port && i.config.id != excludeId,
    );
  }

  @override
  void dispose() {
    for (final instance in _instances) {
      instance.server.stop();
      instance.server.dispose();
      instance.controller.dispose();
    }
    super.dispose();
  }
}
