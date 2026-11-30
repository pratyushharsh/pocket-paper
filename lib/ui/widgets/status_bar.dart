import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../server/print_server.dart';

// ─────────────────────────────────────────────────────────────────────────────
// StatusBar — Displays the server's current connection state:
// IP address, port, listening status, and connected client count.
// Features an animated pulsing indicator dot.
// ─────────────────────────────────────────────────────────────────────────────

class StatusBar extends StatelessWidget {
  const StatusBar({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Consumer<PrintServer>(
      builder: (context, server, _) {
        final info = server.connectionInfo;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainer.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: theme.colorScheme.outline.withValues(alpha: 0.5),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              // ─── Pulsing status indicator ───────────────────
              _StatusDot(isActive: info.isListening),
              const SizedBox(width: 12),

              // ─── IP and Port ────────────────────────────────
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      info.isListening
                          ? '${info.localIp}:${info.port}'
                          : 'Server Stopped',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: info.isListening
                            ? theme.colorScheme.onSurface
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      info.isListening
                          ? 'Listening for connections'
                          : 'Tap play to start',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),

              // ─── Connected clients badge ────────────────────
              if (info.isListening) ...[
                PopupMenuButton<void>(
                  enabled: info.connectedClients > 0,
                  tooltip: 'Active connections',
                  position: PopupMenuPosition.under,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  color: theme.colorScheme.surfaceContainer,
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      enabled: false,
                      height: 28,
                      child: Text(
                        'ACTIVE CLIENTS',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    ...info.activeClients.map(
                      (addr) => PopupMenuItem(
                        enabled: false,
                        height: 32,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.circle,
                              size: 6,
                              color: Color(0xFF4CAF50),
                            ),
                            const SizedBox(width: 8),
                            Text(addr, style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: info.connectedClients > 0
                          ? const Color(0xFF00BFA6).withValues(alpha: 0.15)
                          : theme.colorScheme.outline.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: info.connectedClients > 0
                            ? const Color(0xFF00BFA6).withValues(alpha: 0.4)
                            : theme.colorScheme.outline.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.devices,
                          size: 14,
                          color: info.connectedClients > 0
                              ? const Color(0xFF00BFA6)
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${info.connectedClients}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: info.connectedClients > 0
                                ? const Color(0xFF00BFA6)
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _StatusDot — Animated pulsing circle indicator.
// Green when active, red/grey when stopped.
// ─────────────────────────────────────────────────────────────────────────────

class _StatusDot extends StatefulWidget {
  final bool isActive;

  const _StatusDot({required this.isActive});

  @override
  State<_StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<_StatusDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    );
    _animation = Tween<double>(
      begin: 0.4,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
    if (widget.isActive) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(_StatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.isActive && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.isActive
        ? const Color(0xFF4CAF50) // Green
        : const Color(0xFF9E9E9E); // Grey

    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        return Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            boxShadow: widget.isActive
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: _animation.value * 0.6),
                      blurRadius: 8,
                      spreadRadius: _animation.value * 2,
                    ),
                  ]
                : null,
          ),
        );
      },
    );
  }
}
