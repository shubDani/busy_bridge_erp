import 'package:flutter/material.dart';
import '../../utils/utils.dart';

class RenameMappingDialog extends StatefulWidget {
  final List<Map<String, String>> newItems;
  final List<String> existingNames;
  const RenameMappingDialog({super.key, required this.newItems, required this.existingNames});
  @override
  State<RenameMappingDialog> createState() => _RenameMappingDialogState();
}

class _RenameMappingDialogState extends State<RenameMappingDialog> {
  final Map<String, String> _mappings = {};
  late final List<DropdownMenuItem<String>> _cachedDropdownItems;

  @override
  void initState() {
    super.initState();
    for (var item in widget.newItems) {
      _mappings[item['name']!] = '-- Add as New Item --';
    }

    // Cache dropdown menu items once so we don't allocate millions of widgets inside itemBuilder
    final options = ['-- Add as New Item --', ...widget.existingNames.take(250)];
    _cachedDropdownItems = options
        .map((o) => DropdownMenuItem(
              value: o,
              child: Text(o, overflow: TextOverflow.ellipsis, maxLines: 1),
            ))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = ResponsiveLayout.isMobile(context);

    return AlertDialog(
      title: const Text('Review New Items (Map Renames)', style: TextStyle(fontWeight: FontWeight.bold)),
      content: SizedBox(
        width: ResponsiveLayout.dialogWidth(context, maxWidth: 750),
        height: ResponsiveLayout.dialogHeight(context, maxHeight: 550),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Action Required: Select OLD name from drop-down to transfer stock/history, or leave as Add as New.',
              style: TextStyle(fontSize: 13, color: Color(0xFF475569)),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.separated(
                itemCount: widget.newItems.length,
                separatorBuilder: (_, _) => const Divider(height: 1, color: Color(0xFFE2E8F0)),
                itemBuilder: (ctx, i) {
                  final newItem = widget.newItems[i]['name']!;
                  final unit = widget.newItems[i]['unit'] ?? '';
                  if (isMobile) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(newItem, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14))),
                              if (unit.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEFF6FF),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: const Color(0xFFBFDBFE)),
                                  ),
                                  child: Text(unit, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8))),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          DropdownButtonFormField<String>(
                            initialValue: _mappings[newItem] ?? '-- Add as New Item --',
                            isExpanded: true,
                            items: _cachedDropdownItems,
                            onChanged: (v) => setState(() => _mappings[newItem] = v!),
                            decoration: const InputDecoration(isDense: true),
                          ),
                        ],
                      ),
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 1,
                          child: Row(
                            children: [
                              Expanded(child: Text(newItem, style: const TextStyle(fontWeight: FontWeight.bold))),
                              if (unit.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEFF6FF),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: const Color(0xFFBFDBFE)),
                                  ),
                                  child: Text(unit, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8))),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 1,
                          child: DropdownButtonFormField<String>(
                            initialValue: _mappings[newItem] ?? '-- Add as New Item --',
                            isExpanded: true,
                            items: _cachedDropdownItems,
                            onChanged: (v) => setState(() => _mappings[newItem] = v!),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, null), child: const Text('Cancel')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF059669), foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(context, _mappings),
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}