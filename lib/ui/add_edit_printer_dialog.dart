import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/printer_manager.dart';
import '../models/printer_config.dart';

// ─────────────────────────────────────────────────────────────────────────────
// AddEditPrinterDialog — Modal sheet for creating or editing a virtual printer.
// Supports both Receipt (ESC/POS) and Laser/A4 (IPP/PDF) printer types.
// ─────────────────────────────────────────────────────────────────────────────

class AddEditPrinterDialog extends StatefulWidget {
  final PrinterManager manager;

  /// Null = create new printer; non-null = edit existing.
  final PrinterConfig? existing;

  const AddEditPrinterDialog({super.key, required this.manager, this.existing});

  @override
  State<AddEditPrinterDialog> createState() => _AddEditPrinterDialogState();
}

class _AddEditPrinterDialogState extends State<AddEditPrinterDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _udpPortCtrl;
  late final TextEditingController _snmpPortCtrl;
  late int _selectedColor;
  late PrinterType _printerType;
  late bool _udpEnabled;
  late bool _bonjourEnabled;
  late bool _snmpEnabled;
  late String _printerModel;
  String? _portError;

  bool get _isEditing => widget.existing != null;
  bool get _isReceipt => _printerType == PrinterType.receipt;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _printerType = e?.printerType ?? PrinterType.receipt;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _portCtrl = TextEditingController(
      text: e?.port.toString() ?? _printerType.defaultPort.toString(),
    );
    _udpPortCtrl = TextEditingController(text: e?.udpPort?.toString() ?? '');
    _snmpPortCtrl = TextEditingController(
      text: e?.snmpPort?.toString() ?? '10161',
    );
    _selectedColor = e?.colorValue ?? kPrinterColorPresets.first;
    _udpEnabled = e?.udpPort != null;
    _bonjourEnabled = e?.bonjourEnabled ?? true;
    _snmpEnabled = e?.snmpEnabled ?? false;
    _printerModel = e?.printerModel ?? _printerType.models.first;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _portCtrl.dispose();
    _udpPortCtrl.dispose();
    _snmpPortCtrl.dispose();
    super.dispose();
  }

  /// Called when the printer type is changed — resets type-specific defaults.
  void _onTypeChanged(PrinterType type) {
    if (type == _printerType) return;
    setState(() {
      _printerType = type;
      _printerModel = type.models.first;
      _portCtrl.text = type.defaultPort.toString();
      // Disable receipt-specific features for laser printers
      if (type == PrinterType.laser) {
        _udpEnabled = false;
      }
    });
  }

  Future<void> _save() async {
    // Validate port uniqueness manually
    final port = int.tryParse(_portCtrl.text);
    if (port != null) {
      final inUse = widget.manager.isPortInUse(
        port,
        excludeId: widget.existing?.id,
      );
      if (inUse) {
        setState(() => _portError = 'Port $port is already in use');
        return;
      }
    }

    if (!_formKey.currentState!.validate()) return;

    final config = PrinterConfig(
      id:
          widget.existing?.id ??
          'printer-${DateTime.now().millisecondsSinceEpoch}',
      name: _nameCtrl.text.trim(),
      port: int.parse(_portCtrl.text),
      printerType: _printerType,
      udpPort: _isReceipt && _udpEnabled
          ? int.tryParse(_udpPortCtrl.text)
          : null,
      colorValue: _selectedColor,
      bonjourEnabled: _bonjourEnabled,
      snmpEnabled: _snmpEnabled,
      snmpPort: _snmpEnabled ? int.tryParse(_snmpPortCtrl.text) : null,
      printerModel: _printerModel,
    );

    if (_isEditing) {
      await widget.manager.updatePrinter(config);
    } else {
      await widget.manager.addPrinter(config);
    }

    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Dialog(
      backgroundColor: theme.colorScheme.surfaceContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ─── Title ─────────────────────────────────────
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Color(_selectedColor).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          _printerType.icon,
                          color: Color(_selectedColor),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        _isEditing ? 'Edit Printer' : 'Add Printer',
                        style: theme.textTheme.titleLarge,
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // ─── Printer Type selector ──────────────────────
                  _SectionHeader(label: 'Printer Type', theme: theme),
                  const SizedBox(height: 10),
                  Row(
                    children: PrinterType.values.map((type) {
                      final isSelected = _printerType == type;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: type != PrinterType.values.last ? 8 : 0,
                          ),
                          child: _TypeCard(
                            type: type,
                            isSelected: isSelected,
                            accentColor: Color(_selectedColor),
                            onTap: () => _onTypeChanged(type),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),

                  // ─── Name field ────────────────────────────────
                  TextFormField(
                    controller: _nameCtrl,
                    style: theme.textTheme.bodyLarge,
                    decoration: _inputDecoration(
                      theme,
                      'Printer Name',
                      hint: _isReceipt
                          ? 'e.g. Kitchen, Bar, Main'
                          : 'e.g. Office, Lab',
                    ),
                    textCapitalization: TextCapitalization.words,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Enter a name';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // ─── Port field ────────────────────────────────
                  TextFormField(
                    controller: _portCtrl,
                    style: theme.textTheme.bodyLarge,
                    decoration: _inputDecoration(
                      theme,
                      _isReceipt ? 'TCP Port' : 'IPP Port',
                      hint: _printerType.defaultPort.toString(),
                      errorText: _portError,
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) {
                      if (_portError != null) {
                        setState(() => _portError = null);
                      }
                    },
                    validator: (v) {
                      final port = int.tryParse(v ?? '');
                      if (port == null) return 'Enter a valid port number';
                      if (port < 1024 || port > 65535) {
                        return 'Port must be between 1024 and 65535';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // ─── Printer Model dropdown ─────────────────────
                  DropdownButtonFormField<String>(
                    initialValue: _printerType.models.contains(_printerModel)
                        ? _printerModel
                        : _printerType.models.first,
                    decoration: _inputDecoration(theme, 'Printer Model'),
                    dropdownColor: theme.colorScheme.surfaceContainer,
                    style: theme.textTheme.bodyLarge,
                    items: _printerType.models.map((model) {
                      return DropdownMenuItem(value: model, child: Text(model));
                    }).toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _printerModel = v);
                    },
                  ),
                  const SizedBox(height: 20),

                  // ─── Receipt-only: EPSON JPOS UDP toggle + port ──
                  if (_isReceipt) ...[
                    _SectionHeader(label: 'EPSON JPOS Status', theme: theme),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Switch(
                          value: _udpEnabled,
                          activeTrackColor: Color(_selectedColor),
                          onChanged: (v) => setState(() => _udpEnabled = v),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'ENPC UDP Responder',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: _udpEnabled
                                  ? theme.colorScheme.onSurface
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_udpEnabled) ...[
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _udpPortCtrl,
                        style: theme.textTheme.bodyLarge,
                        decoration: _inputDecoration(
                          theme,
                          'UDP Status Port',
                          hint: '2000',
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        validator: (v) {
                          if (!_udpEnabled) return null;
                          final port = int.tryParse(v ?? '');
                          if (port == null) return 'Enter a valid port';
                          if (port < 1024 || port > 65535) {
                            return 'Port must be between 1024 and 65535';
                          }
                          return null;
                        },
                      ),
                    ],
                    const SizedBox(height: 20),
                  ],

                  // ─── Network Discovery ──────────────────────────
                  _SectionHeader(label: 'Network Discovery', theme: theme),
                  const SizedBox(height: 8),

                  // Bonjour / mDNS toggle
                  Row(
                    children: [
                      Switch(
                        value: _bonjourEnabled,
                        activeTrackColor: Color(_selectedColor),
                        onChanged: (v) => setState(() => _bonjourEnabled = v),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Bonjour / mDNS',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: _bonjourEnabled
                                    ? theme.colorScheme.onSurface
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              _isReceipt
                                  ? 'Advertise as _pdl-datastream._tcp'
                                  : 'Advertise as _ipp._tcp',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),

                  // SNMP toggle + port
                  Row(
                    children: [
                      Switch(
                        value: _snmpEnabled,
                        activeTrackColor: Color(_selectedColor),
                        onChanged: (v) => setState(() => _snmpEnabled = v),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'SNMP Status',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: _snmpEnabled
                                    ? theme.colorScheme.onSurface
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              'Respond to printer MIB queries',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_snmpEnabled) ...[
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _snmpPortCtrl,
                      style: theme.textTheme.bodyLarge,
                      decoration: _inputDecoration(
                        theme,
                        'SNMP Port',
                        hint: '10161',
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      validator: (v) {
                        if (!_snmpEnabled) return null;
                        final port = int.tryParse(v ?? '');
                        if (port == null) return 'Enter a valid port';
                        if (port < 1024 || port > 65535) {
                          return 'Port must be between 1024 and 65535';
                        }
                        return null;
                      },
                    ),
                  ],

                  const SizedBox(height: 20),
                  Text(
                    'Accent Color',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: kPrinterColorPresets.map((colorValue) {
                      final isSelected = _selectedColor == colorValue;
                      return GestureDetector(
                        onTap: () =>
                            setState(() => _selectedColor = colorValue),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(colorValue),
                            border: isSelected
                                ? Border.all(color: Colors.white, width: 2.5)
                                : null,
                            boxShadow: isSelected
                                ? [
                                    BoxShadow(
                                      color: Color(
                                        colorValue,
                                      ).withValues(alpha: 0.5),
                                      blurRadius: 8,
                                      spreadRadius: 1,
                                    ),
                                  ]
                                : null,
                          ),
                          child: isSelected
                              ? const Icon(
                                  Icons.check,
                                  size: 16,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 28),

                  // ─── Actions ────────────────────────────────────
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _save,
                        icon: Icon(
                          _isEditing ? Icons.save_rounded : Icons.add_rounded,
                          size: 18,
                        ),
                        label: Text(_isEditing ? 'Save' : 'Add Printer'),
                        style: FilledButton.styleFrom(
                          backgroundColor: Color(_selectedColor),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(
    ThemeData theme,
    String label, {
    String? hint,
    String? errorText,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: errorText,
      labelStyle: TextStyle(color: theme.colorScheme.onSurfaceVariant),
      filled: true,
      fillColor: theme.colorScheme.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: theme.colorScheme.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(
          color: theme.colorScheme.outline.withValues(alpha: 0.5),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Color(_selectedColor), width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: theme.colorScheme.error),
      ),
    );
  }
}

// ─── Printer Type selection card ─────────────────────────────────────────────

class _TypeCard extends StatelessWidget {
  final PrinterType type;
  final bool isSelected;
  final Color accentColor;
  final VoidCallback onTap;

  const _TypeCard({
    required this.type,
    required this.isSelected,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          color: isSelected
              ? accentColor.withValues(alpha: 0.12)
              : theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected
                ? accentColor
                : theme.colorScheme.outline.withValues(alpha: 0.4),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(
              type.icon,
              size: 28,
              color: isSelected
                  ? accentColor
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 8),
            Text(
              type.label,
              style: theme.textTheme.labelLarge?.copyWith(
                color: isSelected ? accentColor : theme.colorScheme.onSurface,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 2),
            Text(
              type.description,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 10,
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Section header label ────────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  final String label;
  final ThemeData theme;

  const _SectionHeader({required this.label, required this.theme});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 14,
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }
}
