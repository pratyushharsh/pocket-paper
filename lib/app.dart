import 'package:flutter/material.dart';

import 'ui/home_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PocketPaperApp — MaterialApp with a dark, premium theme.
// Uses deep charcoal backgrounds with amber accent for a professional look.
// ─────────────────────────────────────────────────────────────────────────────

class PocketPaperApp extends StatelessWidget {
  const PocketPaperApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pocket Paper',
      debugShowCheckedModeBanner: false,
      theme: _buildDarkTheme(),
      home: const HomeScreen(),
    );
  }

  ThemeData _buildDarkTheme() {
    const primary = Color(0xFFFFC107); // Amber
    const surface = Color(0xFF1A1A2E); // Deep charcoal-navy
    const surfaceContainer = Color(0xFF16213E);
    const card = Color(0xFF1E2A47);
    const onSurface = Color(0xFFE8E8E8);
    const onSurfaceDim = Color(0xFF9A9AB0);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: surface,
      colorScheme: const ColorScheme.dark(
        primary: primary,
        secondary: Color(0xFF00BFA6), // Teal accent
        surface: surface,
        surfaceContainer: surfaceContainer,
        onSurface: onSurface,
        onSurfaceVariant: onSurfaceDim,
        error: Color(0xFFEF5350),
        outline: Color(0xFF2A3A5C),
      ),
      cardTheme: const CardThemeData(
        color: card,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
      ),
      fontFamily: 'Inter',
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          color: onSurface,
        ),
        headlineMedium: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w600,
          color: onSurface,
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: onSurface,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: onSurface,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: onSurface,
        ),
        bodyMedium: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w400,
          color: onSurfaceDim,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: onSurface,
        ),
        labelSmall: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.5,
          color: onSurfaceDim,
        ),
      ),
      iconTheme: const IconThemeData(color: onSurfaceDim, size: 22),
      dividerTheme: const DividerThemeData(
        color: Color(0xFF2A3A5C),
        thickness: 1,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: Color(0xFF1A1A2E),
        elevation: 4,
        shape: CircleBorder(),
      ),
    );
  }
}
