import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'controller/printer_manager.dart';

// ─────────────────────────────────────────────────────────────────────────────
// main.dart — Application entry point.
// Initializes the Provider tree with a single PrinterManager which owns
// all individual PocketPaperInstances (config + server + controller).
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ChangeNotifierProvider(
      create: (_) => PrinterManager(),
      child: const PocketPaperApp(),
    ),
  );
}
