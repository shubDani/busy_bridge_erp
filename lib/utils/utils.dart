import 'package:flutter/material.dart';
import '../models/models.dart';
import 'unit_helper.dart';
export 'responsive_layout.dart';
export 'unit_helper.dart';
export 'secret_code_helper.dart';
export 'app_storage_helper.dart';
export '../widgets/app_logo.dart';

class SearchHelper {
  static final RegExp _wsRegex = RegExp(r'\s+');

  static List<ItemModel> filter(List<ItemModel> items, String query, {int? limit}) {
    final cleanQuery = query.replaceAll('|', ' ').replaceAll('"', ' ').trim().toLowerCase();
    if (cleanQuery.isEmpty) return items;
    final tokens = cleanQuery.split(_wsRegex).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return items;

    final trimmedQuery = query.trim();
    final scored = <MapEntry<ItemModel, int>>[];

    for (final item in items) {
      final nameLower = item.nameLower;
      final aliasLower = item.aliasLower;
      final groupLower = item.groupLower;

      // Check if query is exact barcode ID
      if (item.id == trimmedQuery) {
        scored.add(MapEntry(item, 1000));
        continue;
      }

      // Fast check: all tokens match across name, alias, or group (zero string allocation)
      final allMatch = tokens.every((t) => nameLower.contains(t) || aliasLower.contains(t) || groupLower.contains(t));
      if (!allMatch) continue;

      int score = 0;
      // Name matches
      if (nameLower == cleanQuery) {
        score += 500;
      } else if (nameLower.startsWith(cleanQuery) || nameLower.startsWith(tokens.first)) {
        score += 200;
      } else if (nameLower.contains(cleanQuery)) {
        score += 150;
      } else if (tokens.every((t) => nameLower.contains(t))) {
        score += 100;
      }

      // Alias matches
      if (aliasLower == cleanQuery) {
        score += 400;
      } else if (aliasLower.startsWith(cleanQuery)) {
        score += 180;
      } else if (tokens.every((t) => aliasLower.contains(t))) {
        score += 90;
      }

      // Token proximity bonus
      if (tokens.length > 1 && nameLower.contains(tokens.join(' '))) {
        score += 50;
      }

      scored.add(MapEntry(item, score));
    }

    scored.sort((a, b) {
      final cmp = b.value.compareTo(a.value);
      if (cmp != 0) return cmp;
      return a.key.name.compareTo(b.key.name);
    });

    final results = limit != null && limit < scored.length ? scored.take(limit) : scored;
    return results.map((e) => e.key).toList();
  }
}


// ===== NEW: CANCELLATION TOKEN =====
class CancellationToken {
  bool isCancelled = false;
  void cancel() => isCancelled = true;
}

class AppOverlay {
  static BuildContext? _loaderContext;

  static void showLoader(BuildContext context, String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (ctx) {
        _loaderContext = ctx;
        return PopScope(
          canPop: false,
          child: Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(width: 20),
                  Flexible(
                    child: Text(message, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static void showProgressDialog(BuildContext context, ValueNotifier<String> message, ValueNotifier<double> progress, {CancellationToken? cancelToken}) {
    showDialog(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (ctx) {
        _loaderContext = ctx;
        return PopScope(
          canPop: false,
          child: Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: ValueListenableBuilder<double>(
                valueListenable: progress,
                builder: (context, val, child) {
                  return ValueListenableBuilder<String>(
                    valueListenable: message,
                    builder: (context, msg, child) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(msg, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                          const SizedBox(height: 20),
                          LinearProgressIndicator(value: val > 0 ? val : null, minHeight: 10, borderRadius: BorderRadius.circular(10)),
                          const SizedBox(height: 10),
                          Text('${(val * 100).toStringAsFixed(1)}%', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blue)),
                          
                          // ===== NEW: CANCEL BUTTON =====
                          if (cancelToken != null) ...[
                            const SizedBox(height: 20),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.red, 
                                foregroundColor: Colors.white,
                                minimumSize: const Size(double.infinity, 45),
                              ),
                              icon: const Icon(Icons.cancel),
                              label: Text(cancelToken.isCancelled ? "Aborting task..." : "Cancel Task"),
                              onPressed: cancelToken.isCancelled ? null : () {
                                cancelToken.cancel();
                                message.value = "Cancelling... Discarding pending items.";
                              },
                            )
                          ]
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  static void hideLoader(BuildContext context) {
    if (_loaderContext != null) {
      final ctx = _loaderContext!;
      _loaderContext = null;
      if (ctx.mounted) {
        Navigator.of(ctx).pop();
        return;
      }
    }
    final nav = Navigator.of(context, rootNavigator: true);
    if (nav.canPop()) {
      nav.pop();
    }
  }
}

// Global Autocomplete Dropdown
class SmartSearchDropdown extends StatelessWidget {
  final List<ItemModel> allItems;
  final TextEditingController controller;
  final FocusNode focusNode;
  final Function(ItemModel) onSelected;
  final Function(String)? onSubmitted;
  final Function(String)? onChanged;
  final String hintText;
  final IconData icon;

  const SmartSearchDropdown({
    super.key, required this.allItems, required this.controller, required this.focusNode,
    required this.onSelected, this.onSubmitted, this.onChanged, required this.hintText, required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<ItemModel>(
      textEditingController: controller, focusNode: focusNode, displayStringForOption: (item) => item.name,
      optionsBuilder: (TextEditingValue textValue) {
        if (textValue.text.trim().isEmpty) return const Iterable<ItemModel>.empty();
        return SearchHelper.filter(allItems, textValue.text, limit: 30);
      },
      onSelected: onSelected,
      fieldViewBuilder: (ctx, txtCtrl, fNode, onSub) {
        return TextField(
          controller: txtCtrl, focusNode: fNode, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          decoration: InputDecoration(
            hintText: hintText, prefixIcon: Icon(icon, color: const Color(0xFF2563EB)),
            suffixIcon: IconButton(icon: const Icon(Icons.clear), onPressed: () { txtCtrl.clear(); if (onChanged != null) onChanged!(''); }),
          ),
          onChanged: onChanged,
          onSubmitted: (val) { onSub(); if (onSubmitted != null) onSubmitted!(val); },
        );
      },
      optionsViewBuilder: (ctx, onSelected, options) {
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 8.0, borderRadius: BorderRadius.circular(8), clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: 350,
                maxWidth: MediaQuery.sizeOf(ctx).width < 682 ? (MediaQuery.sizeOf(ctx).width - 32) : 650,
              ),
              child: ListView.separated(
                padding: EdgeInsets.zero, shrinkWrap: false, itemCount: options.length,
                separatorBuilder: (_, _) => const Divider(height: 1, color: Color(0xFFE2E8F0)),
                itemBuilder: (ctx, i) {
                  final item = options.elementAt(i);
                  return ListTile(
                    tileColor: Colors.white, hoverColor: const Color(0xFFF1F5F9), leading: const Icon(Icons.inventory_2, color: Color(0xFF64748B)),
                    title: Text(item.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    subtitle: Text('Alias: ${item.alias}  |  Group: ${item.group}'),
                    trailing: Text('${UnitHelper.formatQty(item.stock)} ${UnitHelper.normalize(item.unit)}', style: const TextStyle(color: Color(0xFF059669), fontWeight: FontWeight.bold, fontSize: 14)),
                    onTap: () => onSelected(item),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
