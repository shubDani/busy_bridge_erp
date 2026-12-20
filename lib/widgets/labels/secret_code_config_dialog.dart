import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../utils/responsive_layout.dart';
import '../../utils/secret_code_helper.dart';

class SecretCodeConfigResult {
  final SecretCodeConfig config;
  final String generatedCode;
  final bool saveAsDefault;

  const SecretCodeConfigResult({
    required this.config,
    required this.generatedCode,
    required this.saveAsDefault,
  });
}

/// Dialog allowing users to use the default random Secret Code generator
/// or create and save their own custom Secret Code rule for future sessions.
class SecretCodeConfigDialog extends StatefulWidget {
  final SecretCodeConfig initialConfig;

  const SecretCodeConfigDialog({
    super.key,
    required this.initialConfig,
  });

  @override
  State<SecretCodeConfigDialog> createState() => _SecretCodeConfigDialogState();
}

class _SecretCodeConfigDialogState extends State<SecretCodeConfigDialog> {
  late SecretCodeMode _mode;
  late int _length;
  late final TextEditingController _prefixCtrl;
  late final TextEditingController _customValueCtrl;
  late String _previewCode;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialConfig.mode;
    _length = widget.initialConfig.safeLength;
    _prefixCtrl = TextEditingController(text: widget.initialConfig.prefix);
    _customValueCtrl = TextEditingController(text: widget.initialConfig.customValue);
    _previewCode = _buildConfig().generate();
  }

  @override
  void dispose() {
    _prefixCtrl.dispose();
    _customValueCtrl.dispose();
    super.dispose();
  }

  SecretCodeConfig _buildConfig() {
    return SecretCodeConfig(
      mode: _mode,
      length: _length,
      prefix: _prefixCtrl.text.trim().toUpperCase(),
      customValue: _customValueCtrl.text.trim().toUpperCase(),
    );
  }

  void _refreshPreview() {
    setState(() {
      _previewCode = _buildConfig().generate();
    });
  }

  void _finish({required bool saveAsDefault}) {
    final config = _buildConfig();
    Navigator.pop(
      context,
      SecretCodeConfigResult(
        config: config,
        generatedCode: config.generate(),
        saveAsDefault: saveAsDefault,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isFixed = _mode == SecretCodeMode.fixedCustom;

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.vpn_key_rounded, color: Color(0xFF0284C7)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Custom Secret Code Setup',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: ResponsiveLayout.dialogWidth(context, maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<SecretCodeMode>(
                key: ValueKey('sec_mode_${_mode.id}'),
                isExpanded: true,
                initialValue: _mode,
                decoration: const InputDecoration(
                  labelText: 'Secret Code Generation Rule',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: SecretCodeMode.values
                    .map(
                      (m) => DropdownMenuItem<SecretCodeMode>(
                        value: m,
                        child: Text(m.displayName, style: const TextStyle(fontSize: 13)),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _mode = v);
                  _refreshPreview();
                },
              ),
              const SizedBox(height: 12),

              if (isFixed) ...[
                TextField(
                  controller: _customValueCtrl,
                  autofocus: true,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_\-]')),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Your Own Custom Secret Code',
                    hintText: 'e.g. MYCODE99, SHUBH-01, 8844',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => _refreshPreview(),
                ),
              ] else ...[
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        key: ValueKey('sec_len_$_length'),
                        isExpanded: true,
                        initialValue: _length,
                        decoration: const InputDecoration(
                          labelText: 'Random Length',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: [3, 4, 5, 6, 7, 8]
                            .map((n) => DropdownMenuItem<int>(value: n, child: Text('$n characters')))
                            .toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() => _length = v);
                          _refreshPreview();
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _prefixCtrl,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_\-]')),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Optional Prefix',
                          hintText: 'e.g. AA- or leave blank',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (_) => _refreshPreview(),
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0F9FF),
                  border: Border.all(color: const Color(0xFF7DD3FC)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Generated Preview',
                            style: TextStyle(fontSize: 11, color: Color(0xFF0369A1), fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _previewCode,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.0,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton.filledTonal(
                      icon: const Icon(Icons.casino_rounded),
                      tooltip: 'Generate New Sample',
                      onPressed: _refreshPreview,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        OutlinedButton(
          onPressed: () => _finish(saveAsDefault: false),
          child: const Text('Use Once'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0284C7),
            foregroundColor: Colors.white,
          ),
          icon: const Icon(Icons.star_rounded, size: 17),
          label: const Text('Save Default'),
          onPressed: () => _finish(saveAsDefault: true),
        ),
      ],
    );
  }
}
