import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controller/printer_manager.dart';
import '../models/printer_config.dart';
import 'add_edit_printer_dialog.dart';
import 'paper_roll_view.dart';
import 'widgets/hex_debug_overlay.dart';
import 'widgets/printer_column_header.dart';

// ─────────────────────────────────────────────────────────────────────────────
// HomeScreen — Responsive multi-printer scaffold.
//
// Wide (≥ 900 px):  Tiled column grid — every printer visible at once.
// Narrow (< 900 px): Scrollable tab bar — one printer roll per tab.
// ─────────────────────────────────────────────────────────────────────────────

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  void _showAddDialog(BuildContext context, PrinterManager manager) {
    showDialog<void>(
      context: context,
      builder: (_) => AddEditPrinterDialog(manager: manager),
    );
  }

  void _showEditDialog(
    BuildContext context,
    PrinterManager manager,
    PrinterConfig config,
  ) {
    showDialog<void>(
      context: context,
      builder: (_) => AddEditPrinterDialog(manager: manager, existing: config),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    PrinterManager manager,
    PrinterConfig config,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).colorScheme.surfaceContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Printer'),
        content: Text(
          'Remove "${config.name}" on port ${config.port}?\nThis cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await manager.removePrinter(config.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<PrinterManager>(
      builder: (context, manager, _) {
        return Scaffold(
          body: SafeArea(
            top: false,
            bottom: false,
            child: Padding(
              padding: EdgeInsets.only(
                top: MediaQuery.paddingOf(context).top * 0.5,
              ),
              child: Column(
                children: [
                  // ─── App header ────────────────────────────────────────
                  _AppHeader(
                    onAddPrinter: () => _showAddDialog(context, manager),
                  ),

                  // ─── Main content ──────────────────────────────────────
                  Expanded(
                    child: manager.isLoaded
                        ? _PrinterGrid(
                            manager: manager,
                            onEdit: (c) => _showEditDialog(context, manager, c),
                            onDelete: (c) =>
                                _confirmDelete(context, manager, c),
                          )
                        : const Center(child: CircularProgressIndicator()),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _AppHeader — Branding row with Add Printer button
// ─────────────────────────────────────────────────────────────────────────────

class _AppHeader extends StatelessWidget {
  final VoidCallback onAddPrinter;
  const _AppHeader({required this.onAddPrinter});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          // Icon
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFFFC107), Color(0xFFFF9800)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFFFC107).withValues(alpha: 0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: const Icon(
              Icons.print_rounded,
              color: Color(0xFF1A1A2E),
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Pocket Paper', style: theme.textTheme.titleLarge),
              Text(
                'ESC/POS Network Emulator',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
          const Spacer(),

          // ─── Add printer button
          FilledButton.icon(
            onPressed: onAddPrinter,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add Printer'),
            style: FilledButton.styleFrom(
              backgroundColor: theme.colorScheme.primary,
              foregroundColor: const Color(0xFF1A1A2E),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _PrinterGrid — Switches between tiled grid (wide) and tab view (narrow)
// ─────────────────────────────────────────────────────────────────────────────

class _PrinterGrid extends StatelessWidget {
  final PrinterManager manager;
  final void Function(PrinterConfig) onEdit;
  final void Function(PrinterConfig) onDelete;

  const _PrinterGrid({
    required this.manager,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return constraints.maxWidth >= 900
            ? _WideGrid(manager: manager, onEdit: onEdit, onDelete: onDelete)
            : _NarrowTabs(manager: manager, onEdit: onEdit, onDelete: onDelete);
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _WideGrid — Horizontal tiled columns, one per printer, all visible at once.
// ─────────────────────────────────────────────────────────────────────────────

class _WideGrid extends StatelessWidget {
  final PrinterManager manager;
  final void Function(PrinterConfig) onEdit;
  final void Function(PrinterConfig) onDelete;

  const _WideGrid({
    required this.manager,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final instances = manager.instances;

    if (instances.isEmpty) {
      return _EmptyState(
        onAdd: () {
          showDialog<void>(
            context: context,
            builder: (_) => AddEditPrinterDialog(manager: manager),
          );
        },
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: List.generate(instances.length * 2 - 1, (i) {
        // Odd indices = vertical dividers
        if (i.isOdd) {
          return VerticalDivider(
            width: 1,
            thickness: 1,
            color: theme.colorScheme.outline.withValues(alpha: 0.25),
          );
        }

        final instance = instances[i ~/ 2];
        return Expanded(
          child: _PrinterColumn(
            instance: instance,
            onEdit: () => onEdit(instance.config),
            onDelete: () => onDelete(instance.config),
          ),
        );
      }),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _PrinterColumn — A single printer's column: header + paper roll + action bar
// ─────────────────────────────────────────────────────────────────────────────

class _PrinterColumn extends StatelessWidget {
  final PocketPaperInstance instance;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _PrinterColumn({
    required this.instance,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      children: [
        // ─── Column header ───────────────────────────────────────
        PrinterColumnHeader(
          config: instance.config,
          server: instance.server,
          controller: instance.controller,
          onEdit: onEdit,
          onDelete: onDelete,
          onClear: instance.controller.clear,
        ),

        // ─── Paper roll ──────────────────────────────────────────
        Expanded(
          child: AnimatedBuilder(
            animation: instance.controller,
            builder: (context, _) {
              if (instance.controller.showHexDebug) {
                return LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth > 600) {
                      return Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: PaperRollView(
                              controller: instance.controller,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 12),
                              child: HexDebugOverlay(
                                controller: instance.controller,
                              ),
                            ),
                          ),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        Expanded(
                          flex: 3,
                          child: PaperRollView(controller: instance.controller),
                        ),
                        Expanded(
                          flex: 2,
                          child: HexDebugOverlay(
                            controller: instance.controller,
                          ),
                        ),
                      ],
                    );
                  },
                );
              }
              return PaperRollView(controller: instance.controller);
            },
          ),
        ),

        // ─── Per-column action bar ───────────────────────────────
        _ColumnActionBar(instance: instance, theme: theme),
      ],
    );
  }
}

class _ColumnActionBar extends StatelessWidget {
  final PocketPaperInstance instance;
  final ThemeData theme;

  const _ColumnActionBar({required this.instance, required this.theme});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outline.withValues(alpha: 0.2),
          ),
        ),
      ),
      child: Row(
        children: [
          // Clear
          _Chip(
            icon: Icons.delete_sweep_rounded,
            label: 'Clear',
            onTap: instance.controller.clear,
            color: theme.colorScheme.error,
          ),
          const SizedBox(width: 6),
          // Hex toggle
          AnimatedBuilder(
            animation: instance.controller,
            builder: (context, child) => _Chip(
              icon: instance.controller.showHexDebug
                  ? Icons.code_off_rounded
                  : Icons.code_rounded,
              label: instance.controller.showHexDebug ? 'Hide Hex' : 'Hex',
              onTap: instance.controller.toggleHexDebug,
              color: theme.colorScheme.primary,
              isActive: instance.controller.showHexDebug,
            ),
          ),
          const Spacer(),
          // Start / Stop
          AnimatedBuilder(
            animation: instance.server,
            builder: (context, child) {
              final listening = instance.server.isListening;
              return _Chip(
                icon: listening ? Icons.stop_rounded : Icons.play_arrow_rounded,
                label: listening ? 'Stop' : 'Start',
                onTap: listening
                    ? () => instance.server.stop()
                    : () =>
                          instance.server.start(instance.config.port).then((_) {
                            instance.server.onElements =
                                instance.controller.addElements;
                            instance.server.onRawBytes =
                                instance.controller.addRawBytes;
                          }),
                color: listening
                    ? const Color(0xFFEF5350)
                    : const Color(0xFF4CAF50),
              );
            },
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _NarrowTabs — Tab bar + single paper roll for small screens
// ─────────────────────────────────────────────────────────────────────────────

class _NarrowTabs extends StatelessWidget {
  final PrinterManager manager;
  final void Function(PrinterConfig) onEdit;
  final void Function(PrinterConfig) onDelete;

  const _NarrowTabs({
    required this.manager,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final instances = manager.instances;

    if (instances.isEmpty) {
      return _EmptyState(
        onAdd: () {
          showDialog<void>(
            context: context,
            builder: (_) => AddEditPrinterDialog(manager: manager),
          );
        },
      );
    }

    return DefaultTabController(
      length: instances.length,
      child: Column(
        children: [
          // ─── Scrollable tab bar ─────────────────────────────────
          Container(
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: instances.map((i) => _PrinterTab(instance: i)).toList(),
              indicatorColor: Theme.of(context).colorScheme.primary,
              labelColor: Theme.of(context).colorScheme.primary,
            ),
          ),

          // ─── Tab body ────────────────────────────────────────────
          Expanded(
            child: TabBarView(
              children: instances
                  .map(
                    (i) => _PrinterColumn(
                      instance: i,
                      onEdit: () => onEdit(i.config),
                      onDelete: () => onDelete(i.config),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrinterTab extends StatelessWidget {
  final PocketPaperInstance instance;
  const _PrinterTab({required this.instance});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: instance.server,
      builder: (context, child) {
        final isListening = instance.server.isListening;
        return Tab(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isListening
                      ? instance.config.color
                      : const Color(0xFF9E9E9E),
                ),
              ),
              const SizedBox(width: 6),
              Text(instance.config.name),
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _EmptyState — Shown when there are no printers yet
// ─────────────────────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  final VoidCallback onAdd;
  const _EmptyState({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.print_disabled_rounded,
            size: 72,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 20),
          Text(
            'No printers configured',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Add a virtual printer to start receiving print jobs.',
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add Printer'),
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _Chip — Small action button used in per-column action bars
// ─────────────────────────────────────────────────────────────────────────────

class _Chip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;
  final bool isActive;

  const _Chip({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.color,
    this.isActive = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isActive ? color.withValues(alpha: 0.15) : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
