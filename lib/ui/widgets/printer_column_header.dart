import 'package:flutter/material.dart';

import '../../controller/print_job_controller.dart';
import '../../models/printer_config.dart';
import '../../server/print_server.dart';
import '../../utils/network_utils.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PrinterColumnHeader — Header chip shown above each printer's paper roll.
// Displays name, port, animated status dot, and an overflow menu for
// edit / delete actions.
// ─────────────────────────────────────────────────────────────────────────────

class PrinterColumnHeader extends StatelessWidget {
  final PrinterConfig config;
  final PrintServer server;
  final PrintJobController controller;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onClear;

  const PrinterColumnHeader({
    super.key,
    required this.config,
    required this.server,
    required this.controller,
    required this.onEdit,
    required this.onDelete,
    required this.onClear,
  });

  void _showIpDialog(BuildContext context) async {
    final theme = Theme.of(context);
    final ips = await getAllDeviceIpAddresses();

    if (!context.mounted) return;

    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: theme.colorScheme.surfaceContainer,
        title: const Text('Network Interfaces'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Connecting to this device? Use one of these IP addresses:',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            ...ips.map(
              (ip) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.link_rounded,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        ip,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AnimatedBuilder(
      animation: Listenable.merge([server, controller]),
      builder: (context, _) {
        final isListening = server.isListening;
        final elementCount = controller.elementCount;
        final clientCount = server.connectionInfo.connectedClients;
        final accent = config.color;

        return Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainer,
            border: Border(
              bottom: BorderSide(
                color: theme.colorScheme.outline.withValues(alpha: 0.3),
              ),
              left: BorderSide(color: accent, width: 3),
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              // ─── Animated status dot ────────────────────────
              _PulseDot(isActive: isListening, color: accent),
              const SizedBox(width: 8),

              // ─── Name + address ─────────────────────────────
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(
                          config.printerType.icon,
                          size: 14,
                          color: accent.withValues(alpha: 0.7),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            config.name,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: accent,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    GestureDetector(
                      onTap: () => _showIpDialog(context),
                      behavior: HitTestBehavior.opaque,
                      child: Tooltip(
                        message: 'Show all network interfaces',
                        child: Text(
                          isListening
                              ? '${server.connectionInfo.localIp}:${config.port}'
                              : ':${config.port} — stopped',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 11,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // ─── Discovery + Client / element counts ──────
              if (server.connectionInfo.isBonjourAdvertised) ...[
                Tooltip(
                  message: 'Bonjour advertised',
                  child: _Badge(
                    icon: Icons.wifi_tethering_rounded,
                    label: 'mDNS',
                    color: const Color(0xFF00BFA6),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (server.connectionInfo.isSnmpRunning) ...[
                Tooltip(
                  message: 'SNMP active',
                  child: _Badge(
                    icon: Icons.query_stats_rounded,
                    label: 'SNMP',
                    color: const Color(0xFFAB47BC),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (clientCount > 0) ...[
                _Badge(
                  icon: Icons.devices,
                  label: '$clientCount',
                  color: const Color(0xFF00BFA6),
                ),
                const SizedBox(width: 6),
              ],
              _Badge(
                icon: Icons.receipt_long_rounded,
                label: '$elementCount',
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),

              // ─── Overflow menu ──────────────────────────────
              PopupMenuButton<_MenuAction>(
                iconSize: 18,
                padding: EdgeInsets.zero,
                tooltip: 'Printer options',
                position: PopupMenuPosition.under,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                color: theme.colorScheme.surfaceContainer,
                onSelected: (action) {
                  switch (action) {
                    case _MenuAction.edit:
                      onEdit();
                    case _MenuAction.clear:
                      onClear();
                    case _MenuAction.delete:
                      onDelete();
                  }
                },
                itemBuilder: (_) => [
                  _menuItem(
                    _MenuAction.edit,
                    Icons.edit_rounded,
                    'Edit',
                    theme.colorScheme.onSurface,
                  ),
                  _menuItem(
                    _MenuAction.clear,
                    Icons.delete_sweep_rounded,
                    'Clear roll',
                    theme.colorScheme.onSurface,
                  ),
                  _menuItem(
                    _MenuAction.delete,
                    Icons.delete_outline_rounded,
                    'Delete printer',
                    theme.colorScheme.error,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  PopupMenuItem<_MenuAction> _menuItem(
    _MenuAction action,
    IconData icon,
    String label,
    Color color,
  ) {
    return PopupMenuItem(
      value: action,
      height: 40,
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(fontSize: 13, color: color)),
        ],
      ),
    );
  }
}

enum _MenuAction { edit, clear, delete }

// ─── Small icon + label badge ─────────────────────────────────────────────────

class _Badge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _Badge({required this.icon, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 11, color: color),
        const SizedBox(width: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ],
    );
  }
}

// ─── Pulsing status dot (self-contained animation) ───────────────────────────

class _PulseDot extends StatefulWidget {
  final bool isActive;
  final Color color;

  const _PulseDot({required this.isActive, required this.color});

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _anim = Tween<double>(
      begin: 0.4,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
    if (widget.isActive) _ctrl.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_PulseDot old) {
    super.didUpdateWidget(old);
    if (widget.isActive && !_ctrl.isAnimating) {
      _ctrl.repeat(reverse: true);
    } else if (!widget.isActive && _ctrl.isAnimating) {
      _ctrl.stop();
      _ctrl.value = 1.0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.isActive ? widget.color : const Color(0xFF9E9E9E);
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, child) => Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          boxShadow: widget.isActive
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: _anim.value * 0.7),
                    blurRadius: 6,
                    spreadRadius: _anim.value * 2,
                  ),
                ]
              : null,
        ),
      ),
    );
  }
}
