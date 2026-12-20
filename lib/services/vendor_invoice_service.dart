import 'dart:convert';
import 'dart:io';
import '../models/models.dart';
import 'catalog_intelligence_service.dart';
import 'supabase_service.dart';

class VendorInvoiceService {
  /// Parses raw text, CSV, or OCR lines into a structured VendorInvoice
  /// and automatically matches lines against the ERP Master Catalog.
  static VendorInvoice parseInvoiceText(String rawText, List<ItemModel> catalogItems) {
    final lines = rawText.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

    String vendorName = 'Vendor / Supplier';
    String invoiceNumber = 'INV-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    DateTime invoiceDate = DateTime.now();

    // 1. Extract Header Information
    for (final line in lines.take(10)) {
      final lower = line.toLowerCase();
      if (lower.contains('m/s') || lower.contains('supplier:') || lower.contains('vendor:')) {
        vendorName = line.replaceAll(RegExp(r'^(?:m/s|supplier:|vendor:)\s*', caseSensitive: false), '').trim();
      }
      final invMatch = RegExp(r'(?:invoice|inv|bill|challan)\s*(?:no|num|#)?[:.\s]*([a-zA-Z0-9\-_/]+)', caseSensitive: false).firstMatch(line);
      if (invMatch != null && invMatch.group(1)!.length >= 3) {
        invoiceNumber = invMatch.group(1)!.trim();
      }
      final dateMatch = RegExp(r'(\d{1,2}[/-]\d{1,2}[/-]\d{2,4})').firstMatch(line);
      if (dateMatch != null) {
        try {
          final parts = dateMatch.group(1)!.split(RegExp(r'[/-]'));
          if (parts.length == 3) {
            int d = int.parse(parts[0]);
            int m = int.parse(parts[1]);
            int y = int.parse(parts[2]);
            if (y < 100) y += 2000;
            if (m > 12) {
              final tmp = d;
              d = m;
              m = tmp;
            }
            invoiceDate = DateTime(y, m, d);
          }
        } catch (_) {}
      }
    }

    // 2. Extract Line Items
    final lineItems = <InvoiceLineItem>[];
    int lineCounter = 1;

    for (final line in lines) {
      final parsedLine = _parseLineItemText(line, 'line_${lineCounter++}', catalogItems);
      if (parsedLine != null) {
        lineItems.add(parsedLine);
      }
    }

    final totalAmount = lineItems.fold<double>(0.0, (sum, item) => sum + (item.amount > 0 ? item.amount : item.quantity * item.rate));

    return VendorInvoice(
      id: 'inv_${DateTime.now().millisecondsSinceEpoch}',
      vendorName: vendorName,
      invoiceNumber: invoiceNumber,
      invoiceDate: invoiceDate,
      items: lineItems,
      totalAmount: totalAmount,
    );
  }

  static InvoiceLineItem? _parseLineItemText(String line, String lineId, List<ItemModel> catalogItems) {
    final lower = line.toLowerCase();
    // Skip obvious header or footer lines
    if (lower.contains('description') || lower.contains('total amount') || lower.contains('subtotal') || lower.contains('cgst') || lower.contains('sgst') || lower.contains('taxable')) {
      return null;
    }

    // Strategy A: Delimited by Tab (\t), Pipe (|), or Comma (,) e.g. Excel or CSV copy paste
    if (line.contains('\t') || line.contains('|') || (line.contains(',') && RegExp(r'\d').hasMatch(line))) {
      final parts = line.split(RegExp(r'[\t|,]+')).map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
      if (parts.length >= 2) {
        final desc = parts[0];
        double? qty;
        String unit = 'PCS';
        double rate = 0.0;
        double amt = 0.0;

        for (int i = 1; i < parts.length; i++) {
          final p = parts[i];
          final cleanNum = p.replaceAll(RegExp(r'[^0-9.]'), '');
          final n = double.tryParse(cleanNum);
          if (n != null && n > 0) {
            if (qty == null) {
              qty = n;
              final unitMatch = RegExp(r'(pcs|pc|nos|no|mtr|mtrs|pkt|set|box)', caseSensitive: false).firstMatch(p);
              if (unitMatch != null) unit = unitMatch.group(1)!.toUpperCase();
            } else if (rate == 0.0) {
              rate = n;
            } else if (amt == 0.0) {
              amt = n;
            }
          } else {
            final unitMatch = RegExp(r'^(pcs|pc|nos|no|mtr|mtrs|pkt|set|box)$', caseSensitive: false).firstMatch(p);
            if (unitMatch != null) unit = unitMatch.group(1)!.toUpperCase();
          }
        }

        if (desc.isNotEmpty && qty != null && qty > 0) {
          final matchResult = matchItemToCatalog(desc, catalogItems);
          return InvoiceLineItem(
            id: lineId,
            rawDescription: desc,
            quantity: qty,
            unit: unit,
            rate: rate,
            amount: amt > 0 ? amt : (qty * rate),
            matchedItem: matchResult['item'] as ItemModel?,
            matchStatus: matchResult['status'] as InvoiceMatchStatus,
            matchConfidence: matchResult['confidence'] as double,
            matchReason: matchResult['reason'] as String,
            topSuggestions: (matchResult['suggestions'] as List<ItemCandidateMatch>?) ?? const [],
          );
        }
      }
    }

    // Strategy B: Standard regex matching e.g. "6205 BEARING NBC 100 PCS 120.00 12000"
    final match = RegExp(r'^(.*?)(?:[\s,]+)(\d+(?:\.\d+)?)\s*(pcs|pc|nos|no|mtr|mtrs|pkt|set|box)?(?:\s+(\d+(?:\.\d+)?))?(?:\s+(\d+(?:\.\d+)?))?$', caseSensitive: false).firstMatch(line);

    if (match != null) {
      final desc = match.group(1)!.trim();
      final qty = double.tryParse(match.group(2) ?? '') ?? 0.0;
      final unit = (match.group(3) ?? 'PCS').toUpperCase();
      final rate = double.tryParse(match.group(4) ?? '') ?? 0.0;
      final amt = double.tryParse(match.group(5) ?? '') ?? (qty * rate);

      if (desc.isNotEmpty && qty > 0) {
        final matchResult = matchItemToCatalog(desc, catalogItems);
        return InvoiceLineItem(
          id: lineId,
          rawDescription: desc,
          quantity: qty,
          unit: unit,
          rate: rate,
          amount: amt,
          matchedItem: matchResult['item'] as ItemModel?,
          matchStatus: matchResult['status'] as InvoiceMatchStatus,
          matchConfidence: matchResult['confidence'] as double,
          matchReason: matchResult['reason'] as String,
          topSuggestions: (matchResult['suggestions'] as List<ItemCandidateMatch>?) ?? const [],
        );
      }
    }

    return null;
  }

  /// Evaluates the catalog against the raw description and returns ranked suggestions
  static List<ItemCandidateMatch> findTopSuggestions(String rawDesc, List<ItemModel> catalog, {int topK = 5}) {
    if (catalog.isEmpty || rawDesc.trim().isEmpty) return [];

    final normDesc = CatalogIntelligenceService.normalizeClerkText(rawDesc);
    final descBrand = CatalogIntelligenceService.extractBrand(normDesc, '', '');
    final descMaterial = CatalogIntelligenceService.extractMaterial(normDesc);
    final descIbr = CatalogIntelligenceService.isIbr(normDesc);
    final descEnd = CatalogIntelligenceService.extractEndConnection(normDesc);
    final descDims = CatalogIntelligenceService.extractDimensions(normDesc);
    final descTokens = CatalogIntelligenceService.extractCoreTokens(normDesc, descBrand);
    final descNumTokens = descTokens.where((t) => RegExp(r'\d').hasMatch(t)).toSet();

    final List<ItemCandidateMatch> candidates = [];

    for (final it in catalog) {
      final normName = CatalogIntelligenceService.normalizeClerkText(it.name);

      // 1. Exact Name Match
      if (normName == normDesc) {
        candidates.add(
          ItemCandidateMatch(
            item: it,
            confidence: 1.0,
            reason: 'Exact Catalog Name Match (100%)',
            status: InvoiceMatchStatus.high,
          ),
        );
        continue;
      }

      // 2. Direct Alias Match
      final cleanAlias = CatalogIntelligenceService.normalizeClerkText(it.alias);
      if (cleanAlias.isNotEmpty) {
        if (cleanAlias == normDesc ||
            (cleanAlias.length >= 3 && cleanAlias.contains(normDesc)) ||
            (normDesc.length >= 3 && normDesc.contains(cleanAlias))) {
          candidates.add(
            ItemCandidateMatch(
              item: it,
              confidence: 0.98,
              reason: 'Direct Alias Match ("${it.alias}")',
              status: InvoiceMatchStatus.high,
            ),
          );
          continue;
        }
      }

      // Guard 1: Strict Brand Integrity (Never cross brands e.g. NBC vs SKF)
      final itBrand = CatalogIntelligenceService.extractBrand(normName, it.alias, it.group);
      if (descBrand != null && itBrand != null && descBrand != itBrand) {
        continue;
      }

      // Guard 2: Material Guard (Never cross materials e.g. MS vs SS)
      final itMaterial = CatalogIntelligenceService.extractMaterial(normName);
      if (descMaterial != null && itMaterial != null && descMaterial != itMaterial) {
        continue;
      }

      // Guard 3: IBR Certification Guard
      final itIbr = CatalogIntelligenceService.isIbr(normName);
      if (descIbr != itIbr) {
        continue;
      }

      // Guard 4: End Connection Guard (Never cross Screwed vs Flanged)
      final itEnd = CatalogIntelligenceService.extractEndConnection(normName);
      if (descEnd != null && itEnd != null && descEnd != itEnd) {
        continue;
      }

      // Guard 5: Dimensions Guard
      final itDims = CatalogIntelligenceService.extractDimensions(normName);
      bool dimsMatched = false;
      if (descDims.isNotEmpty && itDims.isNotEmpty) {
        if (descDims.length != itDims.length) {
          continue;
        }
        bool allMatch = true;
        for (int k = 0; k < descDims.length; k++) {
          if (descDims[k] != itDims[k]) {
            allMatch = false;
            break;
          }
        }
        if (!allMatch) {
          continue;
        }
        dimsMatched = true;
      }

      // Token Similarity & Fuzzy Matching
      final itTokens = CatalogIntelligenceService.extractCoreTokens(normName, itBrand);
      if (itTokens.isEmpty || descTokens.isEmpty) continue;

      final inter = descTokens.intersection(itTokens).length;
      final union = descTokens.union(itTokens).length;
      if (union == 0) continue;

      final jaccard = inter / union;

      // Numeric tokens matching (e.g. 6205, 150, 72x9.5)
      final itNumTokens = itTokens.where((t) => RegExp(r'\d').hasMatch(t)).toSet();
      final numInter = descNumTokens.intersection(itNumTokens).length;
      final bool hasNumericMatch = descNumTokens.isNotEmpty && numInter == descNumTokens.length;

      // Fuzzy token similarity
      double fuzzyBonus = 0.0;
      for (final dt in descTokens) {
        for (final it in itTokens) {
          if (dt != it && dt.length >= 4 && it.length >= 4) {
            final sim = CatalogIntelligenceService.tokenSimilarity(dt, it);
            if (sim >= 0.8) {
              fuzzyBonus += 0.1;
              break;
            }
          }
        }
      }

      double score = (jaccard * 0.45) + (dimsMatched ? 0.30 : 0.0) + (hasNumericMatch ? 0.20 : 0.0) + fuzzyBonus;

      // Brand agreement bonus
      if (descBrand != null && itBrand != null && descBrand == itBrand) {
        score += 0.20;
      }

      // Cross-alias partial
      if (cleanAlias.isNotEmpty && (cleanAlias.contains(normDesc) || normDesc.contains(cleanAlias))) {
        if (score < 0.90) score = 0.90;
      }

      if (score > 1.0) score = 1.0;

      if (score >= 0.38) {
        InvoiceMatchStatus status;
        String reason;
        if (score >= 0.80) {
          status = InvoiceMatchStatus.high;
          reason = dimsMatched
              ? 'High Spec & Dimension Match (${(score * 100).toInt()}%)'
              : 'High Hardware Match (${(score * 100).toInt()}%)';
        } else if (score >= 0.55) {
          status = InvoiceMatchStatus.medium;
          reason = 'Matching Hardware Group & Specs (${(score * 100).toInt()}%)';
        } else {
          status = InvoiceMatchStatus.unmatched;
          reason = 'Suggested Partial Match (${(score * 100).toInt()}%)';
        }

        candidates.add(
          ItemCandidateMatch(
            item: it,
            confidence: score,
            reason: reason,
            status: status,
          ),
        );
      }
    }

    candidates.sort((a, b) => b.confidence.compareTo(a.confidence));
    return candidates.take(topK).toList();
  }

  /// Uses our AI Smart Item Understanding engine to match an invoice description to the Master Database
  static Map<String, dynamic> matchItemToCatalog(String rawDesc, List<ItemModel> catalog) {
    if (catalog.isEmpty || rawDesc.trim().isEmpty) {
      return {
        'item': null,
        'status': InvoiceMatchStatus.unmatched,
        'confidence': 0.0,
        'reason': 'No catalog items available',
        'suggestions': <ItemCandidateMatch>[],
      };
    }

    final suggestions = findTopSuggestions(rawDesc, catalog, topK: 5);

    if (suggestions.isNotEmpty && suggestions.first.confidence >= 0.55) {
      final best = suggestions.first;
      return {
        'item': best.item,
        'status': best.status,
        'confidence': best.confidence,
        'reason': best.reason,
        'suggestions': suggestions,
      };
    }

    return {
      'item': null,
      'status': InvoiceMatchStatus.unmatched,
      'confidence': 0.0,
      'reason': suggestions.isNotEmpty
          ? 'Suggested: "${suggestions.first.item.name}" (${(suggestions.first.confidence * 100).toInt()}%)'
          : 'No confident catalog match found',
      'suggestions': suggestions,
    };
  }

  /// Sends bill image/document bytes to Gemini Vision to extract invoice header and table rows
  static Future<VendorInvoice?> parseInvoiceWithGemini({
    required List<int> imageBytes,
    required String mimeType,
    required String apiKey,
    required List<ItemModel> catalogItems,
  }) async {
    final client = HttpClient();
    try {
      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=$apiKey',
      );

      final base64Image = base64Encode(imageBytes);

      final prompt = '''
Analyze this vendor invoice / delivery challan document. Extract:
1. Vendor name
2. Invoice or Challan number
3. Date (YYYY-MM-DD)
4. Line items table with:
   - "description": product name/spec
   - "quantity": numeric quantity
   - "unit": unit of measure (PCS, MTR, etc.)
   - "rate": unit price (numeric, 0 if not present)
   - "amount": line total amount (numeric, 0 if not present)

Return ONLY valid JSON matching this schema:
{
  "vendorName": "string",
  "invoiceNumber": "string",
  "invoiceDate": "YYYY-MM-DD",
  "items": [
    {"description": "string", "quantity": 10, "unit": "PCS", "rate": 150.0, "amount": 1500.0}
  ]
}
''';

      final request = await client.postUrl(url);
      request.headers.set('Content-Type', 'application/json');
      request.write(jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': prompt},
              {
                'inline_data': {
                  'mime_type': mimeType,
                  'data': base64Image,
                }
              }
            ]
          }
        ]
      }));

      final response = await request.close();
      if (response.statusCode == 200) {
        final respText = await response.transform(utf8.decoder).join();
        final jsonMap = jsonDecode(respText) as Map<String, dynamic>;
        final candidates = jsonMap['candidates'] as List?;
        if (candidates != null && candidates.isNotEmpty) {
          final content = candidates[0]['content'];
          final parts = content['parts'] as List?;
          if (parts != null && parts.isNotEmpty) {
            String text = parts[0]['text']?.toString() ?? '';
            text = text.replaceAll(RegExp(r'^```json\s*', multiLine: true), '');
            text = text.replaceAll(RegExp(r'^```\s*$', multiLine: true), '');
            text = text.trim();

            final invoiceJson = jsonDecode(text) as Map<String, dynamic>;
            final rawItems = invoiceJson['items'] as List? ?? [];

            final lineItems = <InvoiceLineItem>[];
            int counter = 1;
            for (final raw in rawItems) {
              final desc = (raw['description'] ?? '').toString();
              final qty = (raw['quantity'] is num) ? (raw['quantity'] as num).toDouble() : 0.0;
              final unit = (raw['unit'] ?? 'PCS').toString().toUpperCase();
              final rate = (raw['rate'] is num) ? (raw['rate'] as num).toDouble() : 0.0;
              final amount = (raw['amount'] is num) ? (raw['amount'] as num).toDouble() : (qty * rate);

              if (desc.isNotEmpty && qty > 0) {
                final matchResult = matchItemToCatalog(desc, catalogItems);
                lineItems.add(
                  InvoiceLineItem(
                    id: 'gemini_${counter++}',
                    rawDescription: desc,
                    quantity: qty,
                    unit: unit,
                    rate: rate,
                    amount: amount,
                    matchedItem: matchResult['item'] as ItemModel?,
                    matchStatus: matchResult['status'] as InvoiceMatchStatus,
                    matchConfidence: matchResult['confidence'] as double,
                    matchReason: matchResult['reason'] as String,
                    topSuggestions: (matchResult['suggestions'] as List<ItemCandidateMatch>?) ?? const [],
                  ),
                );
              }
            }

            DateTime invDate = DateTime.now();
            if (invoiceJson['invoiceDate'] != null) {
              try {
                invDate = DateTime.parse(invoiceJson['invoiceDate'].toString());
              } catch (_) {}
            }

            return VendorInvoice(
              id: 'gemini_inv_${DateTime.now().millisecondsSinceEpoch}',
              vendorName: (invoiceJson['vendorName'] ?? 'Vendor / Supplier').toString(),
              invoiceNumber: (invoiceJson['invoiceNumber'] ?? 'INV-NEW').toString(),
              invoiceDate: invDate,
              items: lineItems,
              totalAmount: lineItems.fold(0.0, (sum, i) => sum + i.amount),
            );
          }
        }
      }
    } finally {
      client.close();
    }
    return null;
  }

  /// STRICT ACCEPTANCE POSTING WITH REAL-TIME CLOUD BROADCAST:
  /// Updates inventory stock ONLY for explicitly reviewed and accepted line items,
  /// links vendor descriptions as aliases for future instant recognition,
  /// logs audit trail entries, and generates Busy Reconciliation entries.
  /// All changes reflect to other devices in real time via Supabase WebSocket stream.
  static Future<int> acceptAndPostGoodsInward({
    required VendorInvoice invoice,
    required SupabaseService supabaseService,
  }) async {
    final acceptedItems = invoice.items.where((i) => i.isAccepted && i.matchedItem != null).toList();
    if (acceptedItems.isEmpty) return 0;

    int postedCount = 0;

    for (final line in acceptedItems) {
      final targetItem = line.matchedItem!;
      final oldStock = targetItem.stock;
      final newStock = oldStock + line.quantity;

      // 1. Update Inventory Database (Real-time cloud broadcast)
      final success = await supabaseService.updateItemStock(targetItem.id, newStock);
      if (success) {
        postedCount++;

        // 2. Remember vendor description as catalog alias so future scans match at 100%
        if (line.rememberAliasForFuture && line.rawDescription.trim().isNotEmpty) {
          final normDesc = line.rawDescription.trim();
          final existingName = targetItem.name.toLowerCase();
          final existingAlias = targetItem.alias.toLowerCase();
          if (!existingName.contains(normDesc.toLowerCase()) && !existingAlias.contains(normDesc.toLowerCase())) {
            await supabaseService.linkItemAlias(targetItem, normDesc);
          }
        }

        // 3. Record Audit Trail & Broadcast
        await supabaseService.logStockChange(
          StockLogModel(
            id: 'inward_${DateTime.now().millisecondsSinceEpoch}_$postedCount',
            itemId: targetItem.id,
            itemName: targetItem.name,
            change: line.quantity,
            balance: newStock,
            unit: line.unit,
            action: 'Goods Inward (Vendor Bill ${invoice.invoiceNumber} - ${invoice.vendorName})',
            timestamp: DateTime.now(),
          ),
        );

        // 4. Log into Busy Reconciliation Checklist
        await supabaseService.recordBusyReconciliation(
          BusyReconciliationEntry(
            id: 'busy_inward_${DateTime.now().millisecondsSinceEpoch}_$postedCount',
            masterItemName: targetItem.name,
            masterItemId: targetItem.id,
            retiredItemName: line.rawDescription,
            retiredItemId: 'bill_${invoice.invoiceNumber}',
            transferredQty: line.quantity,
            unit: line.unit,
            busyActionNote: 'In Busy: Purchase Bill "${invoice.invoiceNumber}" (${invoice.vendorName}) -> Post +${line.quantity % 1 == 0 ? line.quantity.toInt() : line.quantity} ${line.unit} to "${targetItem.name}"',
            timestamp: DateTime.now(),
          ),
        );
      }
    }

    return postedCount;
  }
}
