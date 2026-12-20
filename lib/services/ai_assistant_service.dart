import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import 'catalog_intelligence_service.dart';
import 'gemini_config.dart';

class AiAssistantService {
  static const List<String> presetPrompts = [
    'Show Pin Bars with stock < 50',
    "Today's dispatches & outflows",
    'Total stock valuation by group',
    'Dead stock idle > 90 days',
    'Find 6205 NBC Bearings in stock',
    'Low stock valves in G.M. Valves',
  ];

  /// Processes user natural language query and generates an intelligent ERP response
  static Future<AiAssistantResponse> processQuery({
    required String query,
    required List<ItemModel> items,
    required List<StockLogModel> logs,
    String? geminiApiKey,
  }) async {
    final cleanQuery = query.trim().toLowerCase();

    // Determine active key from argument or centralized GeminiConfig
    final activeKey = (geminiApiKey != null && geminiApiKey.trim().isNotEmpty)
        ? geminiApiKey.trim()
        : await GeminiConfig.getApiKey();

    // If Gemini API key is configured and valid, attempt AI reasoning
    if (activeKey.isNotEmpty) {
      try {
        final geminiResp = await _queryGemini(
          query: query,
          items: items,
          logs: logs,
          apiKey: activeKey,
        );
        if (geminiResp != null) {
          return geminiResp;
        }
      } catch (_) {
        // Gracefully fallback to local intelligence engine if network/API fails
      }
    }

    // High-performance Local Intelligent NLU Engine
    return _processLocally(cleanQuery, items, logs);
  }

  static AiAssistantResponse _processLocally(
    String query,
    List<ItemModel> items,
    List<StockLogModel> logs,
  ) {
    final currencyFmt = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

    // 1. DISPATCH / OUTFLOW INTENT
    if (_isDispatchQuery(query)) {
      final now = DateTime.now();
      DateTime startDate;
      String periodLabel;

      if (query.contains('yesterday') || query.contains('kal')) {
        startDate = DateTime(now.year, now.month, now.day - 1);
        periodLabel = 'Yesterday';
      } else if (query.contains('week') || query.contains('hafte') || query.contains('7 days')) {
        startDate = now.subtract(const Duration(days: 7));
        periodLabel = 'Last 7 Days';
      } else if (query.contains('month') || query.contains('mahine') || query.contains('30 days')) {
        startDate = now.subtract(const Duration(days: 30));
        periodLabel = 'Last 30 Days';
      } else {
        startDate = DateTime(now.year, now.month, now.day);
        periodLabel = 'Today';
      }

      final periodLogs = logs.where((l) {
        final isOut = l.change < 0 ||
            l.action.toLowerCase().contains('out') ||
            l.action.toLowerCase().contains('dispatch') ||
            l.action.toLowerCase().contains('remove');
        return isOut && l.timestamp.isAfter(startDate);
      }).toList();

      final totalUnits = periodLogs.fold<double>(0.0, (sum, l) => sum + l.change.abs());
      final dispatchedItemIds = periodLogs.map((l) => l.itemId).toSet();
      final matchedItems = items.where((it) => dispatchedItemIds.contains(it.id)).toList();

      return AiAssistantResponse(
        query: query,
        headline: '$periodLabel Dispatches: ${totalUnits.toInt()} Units Dispatched',
        answerMarkdown: periodLogs.isEmpty
            ? 'No dispatches or outflows have been recorded for **$periodLabel**.'
            : 'During **$periodLabel**, a total of **${totalUnits.toInt()} units** were dispatched across **${dispatchedItemIds.length} SKUs** in **${periodLogs.length} audit transactions**.',
        intent: AiQueryIntent.dispatches,
        relevantItems: matchedItems,
        kpis: {
          'Total Dispatched': '${totalUnits.toInt()} units',
          'Transactions': '${periodLogs.length}',
          'SKUs Moved': '${dispatchedItemIds.length}',
          'Period': periodLabel,
        },
        actions: const [
          AiAssistantAction(
            label: 'Open Kiosk Scanner',
            icon: Icons.qr_code_scanner_rounded,
            type: AiActionType.openScanner,
          ),
          AiAssistantAction(
            label: 'View Master Database',
            icon: Icons.storage_rounded,
            type: AiActionType.openDatabase,
          ),
        ],
      );
    }

    // 2. DEAD STOCK / IDLE CAPITAL INTENT
    if (_isDeadStockQuery(query)) {
      final deadStock = CatalogIntelligenceService.findDeadStock(items, logs, minIdleDays: 90);
      final summary = CatalogIntelligenceService.summarizeDeadStock(deadStock);

      return AiAssistantResponse(
        query: query,
        headline: 'Dead Stock Radar: ${summary.totalDeadSkus} Non-Moving SKUs',
        answerMarkdown: summary.totalDeadSkus == 0
            ? 'Good news! No positive-stock items have been completely idle for more than 90 days.'
            : 'Detected **${summary.totalDeadSkus} SKUs** with positive stock that have had **zero dispatches in the past 90+ days**, tying up **${currencyFmt.format(summary.totalTiedUpCapital)}** across **${summary.totalIdleUnits.toInt()} idle units**.',
        intent: AiQueryIntent.deadStock,
        relevantItems: deadStock.map((d) => d.item).take(20).toList(),
        kpis: {
          'Dead SKUs': '${summary.totalDeadSkus}',
          'Tied-Up Capital': currencyFmt.format(summary.totalTiedUpCapital),
          'Idle Units': '${summary.totalIdleUnits.toInt()} units',
        },
        actions: const [
          AiAssistantAction(
            label: 'Open AI Catalog Cleaner',
            icon: Icons.auto_fix_high_rounded,
            type: AiActionType.openCleaner,
          ),
        ],
      );
    }

    // 3. VALUATION / CAPITAL INTENT
    if (_isValuationQuery(query)) {
      double totalCatalogValue = 0.0;
      double totalUnits = 0.0;
      final Map<String, double> groupValues = {};

      for (final it in items) {
        final cleanMrp = it.mrp.replaceAll(RegExp(r'[^0-9.]'), '');
        final price = double.tryParse(cleanMrp) ?? 0.0;
        final itemVal = it.stock * price;
        totalCatalogValue += itemVal;
        totalUnits += it.stock;

        final grp = it.group.trim().isEmpty ? 'General' : it.group.trim();
        groupValues[grp] = (groupValues[grp] ?? 0.0) + itemVal;
      }

      final sortedGroups = groupValues.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));

      final topGroupStr = sortedGroups.take(3).map((e) => '**${e.key}** (${currencyFmt.format(e.value)})').join(', ');

      return AiAssistantResponse(
        query: query,
        headline: 'Warehouse Inventory Valuation: ${currencyFmt.format(totalCatalogValue)}',
        answerMarkdown: 'Your current warehouse holds **${totalUnits.toInt()} units** across **${items.length} SKUs**, representing **${currencyFmt.format(totalCatalogValue)}** in stock capital.\n\nTop categories by value: $topGroupStr.',
        intent: AiQueryIntent.valuation,
        relevantItems: items.where((it) => it.stock > 0).take(20).toList(),
        kpis: {
          'Total Valuation': currencyFmt.format(totalCatalogValue),
          'Active Stock Units': '${totalUnits.toInt()}',
          'Total SKUs': '${items.length}',
          'Top Category': sortedGroups.isNotEmpty ? sortedGroups.first.key : 'N/A',
        },
        actions: const [
          AiAssistantAction(
            label: 'View Master Database',
            icon: Icons.storage_rounded,
            type: AiActionType.openDatabase,
          ),
          AiAssistantAction(
            label: 'AI Reorder Radar',
            icon: Icons.auto_awesome,
            type: AiActionType.openReorder,
          ),
        ],
      );
    }

    // 4. LOW STOCK / SHORTAGE / REORDER INTENT
    if (_isLowStockQuery(query)) {
      // Check for user-specified threshold e.g. "less than 50", "< 50", "<50"
      double threshold = 10.0;
      final threshMatch = RegExp(r'(?:less\s+than|<|kam|below)\s*(\d+)').firstMatch(query);
      if (threshMatch != null) {
        threshold = double.tryParse(threshMatch.group(1)!) ?? 10.0;
      }

      // Check for group filter
      final filteredByGroup = _filterByGroupOrKeywords(query, items);
      final targetPool = filteredByGroup.isNotEmpty ? filteredByGroup : items;

      final lowItems = targetPool.where((it) => it.stock <= threshold).toList();
      lowItems.sort((a, b) => a.stock.compareTo(b.stock));

      return AiAssistantResponse(
        query: query,
        headline: 'Low Stock Alert: ${lowItems.length} SKUs ≤ ${threshold.toInt()} units',
        answerMarkdown: lowItems.isEmpty
            ? 'Great news! No items were found with stock at or below **${threshold.toInt()} units**.'
            : 'Found **${lowItems.length} items** with stock at or below **${threshold.toInt()} units** requiring procurement attention.',
        intent: AiQueryIntent.lowStock,
        relevantItems: lowItems.take(30).toList(),
        kpis: {
          'Critical SKUs': '${lowItems.length}',
          'Threshold': '≤ ${threshold.toInt()}',
          'Out of Stock': '${lowItems.where((i) => i.stock <= 0).length}',
        },
        actions: const [
          AiAssistantAction(
            label: 'Open AI Stock Reorder',
            icon: Icons.auto_awesome,
            type: AiActionType.openReorder,
          ),
          AiAssistantAction(
            label: 'View in Master Database',
            icon: Icons.storage_rounded,
            type: AiActionType.openDatabase,
          ),
        ],
      );
    }

    // 5. PRODUCT / HARDWARE SPEC SEARCH
    final searchMatches = _searchItems(query, items);
    if (searchMatches.isNotEmpty) {
      final totalStock = searchMatches.fold<double>(0.0, (s, i) => s + i.stock);
      final inStockCount = searchMatches.where((i) => i.stock > 0).length;

      return AiAssistantResponse(
        query: query,
        headline: 'Found ${searchMatches.length} Matching SKUs (${totalStock.toInt()} in stock)',
        answerMarkdown: 'Found **${searchMatches.length} SKUs** matching your query. **$inStockCount SKUs** currently have available inventory totaling **${totalStock.toInt()} units**.',
        intent: AiQueryIntent.stockSearch,
        relevantItems: searchMatches.take(30).toList(),
        kpis: {
          'Matches': '${searchMatches.length}',
          'Available Stock': '${totalStock.toInt()} units',
          'In-Stock SKUs': '$inStockCount',
        },
        actions: [
          AiAssistantAction(
            label: 'Filter in Database',
            icon: Icons.search_rounded,
            type: AiActionType.openDatabase,
            payload: query,
          ),
          const AiAssistantAction(
            label: 'AI Stock Reorder',
            icon: Icons.auto_awesome,
            type: AiActionType.openReorder,
          ),
        ],
      );
    }

    // 6. GENERAL FALLBACK SUMMARY
    return AiAssistantResponse(
      query: query,
      headline: 'Warehouse Overview',
      answerMarkdown: 'I could not find exact items for "$query". Here is your quick warehouse summary: **${items.length} total SKUs** in master catalog, with active operations running.',
      intent: AiQueryIntent.general,
      relevantItems: items.take(10).toList(),
      kpis: {
        'Total Catalog': '${items.length}',
      },
      actions: const [
        AiAssistantAction(
          label: 'Master Database',
          icon: Icons.storage_rounded,
          type: AiActionType.openDatabase,
        ),
      ],
    );
  }

  static bool _isDispatchQuery(String q) {
    return q.contains('dispatch') ||
        q.contains('outflow') ||
        q.contains('bheja') ||
        q.contains('nikla') ||
        q.contains('dispatched') ||
        (q.contains('aaj') && q.contains('item')) ||
        (q.contains('today') && q.contains('item'));
  }

  static bool _isDeadStockQuery(String q) {
    return q.contains('dead') ||
        q.contains('non-moving') ||
        q.contains('non moving') ||
        q.contains('idle') ||
        q.contains('slow moving') ||
        q.contains('bekar');
  }

  static bool _isValuationQuery(String q) {
    return q.contains('valuation') ||
        q.contains('worth') ||
        q.contains('value') ||
        q.contains('total cost') ||
        q.contains('kimat') ||
        q.contains('paisa');
  }

  static bool _isLowStockQuery(String q) {
    return q.contains('low stock') ||
        q.contains('shortage') ||
        q.contains('less than') ||
        q.contains('kam stock') ||
        q.contains('khatam') ||
        q.contains('reorder') ||
        q.contains('below') ||
        q.contains('<') ||
        q.contains('under');
  }

  static List<ItemModel> _filterByGroupOrKeywords(String query, List<ItemModel> items) {
    final lower = query.toLowerCase();
    return items.where((it) {
      final grp = it.group.toLowerCase();
      final name = it.name.toLowerCase();
      if (lower.contains('pin bar') && (grp.contains('pin bar') || name.contains('pin bar'))) return true;
      if (lower.contains('bearing') && (grp.contains('bearing') || name.contains('bearing'))) return true;
      if (lower.contains('valve') && (grp.contains('valve') || name.contains('valve'))) return true;
      if (lower.contains('pipe') && (grp.contains('pipe') || name.contains('pipe'))) return true;
      if (lower.contains('bolt') && (grp.contains('bolt') || name.contains('bolt'))) return true;
      if (lower.contains('stenter') && (grp.contains('stenter') || name.contains('stenter'))) return true;
      return false;
    }).toList();
  }

  static List<ItemModel> _searchItems(String query, List<ItemModel> items) {
    final normQuery = CatalogIntelligenceService.normalizeClerkText(query);
    final queryTokens = normQuery.split(RegExp(r'\s+')).where((t) => t.length > 1).toList();
    if (queryTokens.isEmpty) return [];

    final matches = <ItemModel>[];
    for (final it in items) {
      final normName = CatalogIntelligenceService.normalizeClerkText(it.name);
      final normAlias = CatalogIntelligenceService.normalizeClerkText(it.alias);
      final normGroup = it.group.toLowerCase();

      bool allTokens = true;
      for (final t in queryTokens) {
        if (!normName.contains(t) && !normAlias.contains(t) && !normGroup.contains(t)) {
          allTokens = false;
          break;
        }
      }

      if (allTokens) {
        matches.add(it);
      }
    }

    // Sort by stock descending
    matches.sort((a, b) => b.stock.compareTo(a.stock));
    return matches;
  }

  /// Optional Gemini API Integration for deep conversational responses
  static Future<AiAssistantResponse?> _queryGemini({
    required String query,
    required List<ItemModel> items,
    required List<StockLogModel> logs,
    required String apiKey,
  }) async {
    final client = HttpClient();
    try {
      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=$apiKey',
      );

      final totalItems = items.length;
      final lowStockCount = items.where((i) => i.stock <= 5).length;
      final topCategories = items.map((i) => i.group).toSet().take(10).join(', ');

      final promptText = '''
You are the AI Assistant for BusyBridge ERP.
Warehouse Context:
- Total Catalog SKUs: $totalItems
- Low Stock Items (<= 5): $lowStockCount
- Key Product Categories: $topCategories

User Question: "$query"

Provide a concise, direct, professional answer in markdown highlighting exact facts and actionable advice.
''';

      final request = await client.postUrl(url);
      request.headers.set('Content-Type', 'application/json');
      request.write(jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': promptText}
            ]
          }
        ]
      }));

      final response = await request.close();
      if (response.statusCode == 200) {
        final respBody = await response.transform(utf8.decoder).join();
        final jsonMap = jsonDecode(respBody) as Map<String, dynamic>;
        final candidates = jsonMap['candidates'] as List?;
        if (candidates != null && candidates.isNotEmpty) {
          final content = candidates[0]['content'];
          final parts = content['parts'] as List?;
          if (parts != null && parts.isNotEmpty) {
            final text = parts[0]['text']?.toString() ?? '';
            final searchResults = _searchItems(query, items);

            return AiAssistantResponse(
              query: query,
              headline: 'AI Insights for "$query"',
              answerMarkdown: text,
              intent: AiQueryIntent.general,
              relevantItems: searchResults.take(15).toList(),
              kpis: {
                'Catalog SKUs': '$totalItems',
                'Matched Items': '${searchResults.length}',
              },
              actions: const [
                AiAssistantAction(
                  label: 'View Master Database',
                  icon: Icons.storage_rounded,
                  type: AiActionType.openDatabase,
                ),
              ],
            );
          }
        }
      }
    } finally {
      client.close();
    }
    return null;
  }
}
