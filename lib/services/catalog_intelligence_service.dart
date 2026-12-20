import '../models/models.dart';

/// Industrial Hardware AI Intelligence Parser & Duplicate Detection Engine
///
/// Designed specifically for Busy Accounting industrial inventory:
/// - Preserves fractional dimensions (1/2", 3/4", 1-1/2") and matrix specs (72*9.5mm, 44*11mm)
/// - Enforces Strict Brand Integrity (Never merges NBC with SKF, or branded with generic)
/// - Enforces Material Grade & Regulatory Guard (SS304 vs SS316, IBR certified vs non-IBR)
/// - Enforces Valve Type & End Connection Guard (Gate vs Globe, Screwed vs Flanged)
/// - Normalizes clerk compound words & Busy prefixes ("pinbar" -> "pin bar", "X (" prefix)
class CatalogIntelligenceService {
  static final List<String> _knownBrands = [
    'nbc', 'skf', 'fag', 'arb', 'zkl', 'timken', 'koyo', 'ntn', 'nachi', 'hiwin',
    'valson', 'sant', 'utam', 'gm', 'valtech', 'audco', 'leader', 'kitz', 'zoloto',
    'eastman', 'taparia', 'jhalani', 'everest',
    'tata', 'jindal', 'apollo', 'surya',
    'gunatit', 'nalson', 'national', 'harsh', 'vtm', 'vk', 'lintas', 'drp', 'aira',
    'crossbee', 'leo', 'srujan', 'atlas', 'k2', 'rms', 'derby', 'renold', 'aicq',
    'bosch', 'makita', 'dewalt', 'yuri', 'xtra power', 'crossbe'
  ];

  static final Map<String, String> _brandAliases = {
    'gunati': 'gunatit',
    'crossbe': 'crossbee',
    'g.m.': 'gm',
  };

  static final Map<String, String> _decimalToFraction = {
    '0.5': '1/2',
    '0.50': '1/2',
    '0.25': '1/4',
    '0.75': '3/4',
    '1.25': '1-1/4',
    '1.5': '1-1/2',
    '1.50': '1-1/2',
    '2.5': '2-1/2',
    '2.50': '2-1/2',
    '3.5': '3-1/2',
  };

  static final List<String> _hardwareTypes = [
    'ball valve', 'gate valve', 'globe valve', 'check valve', 'butterfly valve',
    'safety valve', 'piston valve', 'air cock', 'bib cock', 'foot valve',
    'steam trap', 'strainer',
    'r/elbow', 'elbow', 'r/tee', 'tee', 'r/socket', 'socket',
    'r/hex nipple', 'hex nipple', 'nipple',
    'r/bush', 'bush', 'r/flange', 'flange', 'union', 'bend',
    'pin bar', 'bearing', 'chain coupling', 'chain wheel', 'chain',
    'patta bolt', 'hex bolt', 'cup bolt', 'foundation bolt', 'nut bolt',
    'pulley block', 'gear trolley',
  ];

  static const Set<String> _stopWords = {
    'pcs', 'pc', 'nos', 'no', 'pkt', 'pkts', 'box', 'boxes',
    'set', 'sets', 'roll', 'rolls', 'mtr', 'mtrs', 'item', 'unit',
    'make', 'heavy', 'duty', 'class', 'type', 'grade', 'per',
  };

  static final Map<String, String> _tradeAbbreviations = {
    'brg': 'bearing',
    'brgs': 'bearing',
    'blt': 'bolt',
    'blts': 'bolt',
    'vlv': 'valve',
    'vlvs': 'valve',
    'flg': 'flanged',
    'flgd': 'flanged',
    'scr': 'screwed',
    'scrd': 'screwed',
    'conv': 'conveyor',
    'cpg': 'coupling',
    'str': 'strainer',
    'nip': 'nipple',
    'elb': 'elbow',
    'soc': 'socket',
    'plg': 'plug',
    'un': 'union',
    'flt': 'flat',
    'csk': 'countersunk',
  };

  // Static pre-compiled regular expressions for ultra-fast, zero-recompilation parsing
  static final RegExp _busyPrefixRegex = RegExp(r'^[xX]\s*\(\s*');
  static final RegExp _busySuffixRegex = RegExp(r'\)\s*$');
  static final RegExp _busyOldPrefixRegex = RegExp(r'^(?:old|retired)\s*-\s*');

  // Single-pass trade abbreviation regex
  static final RegExp _tradeAbbrRegex = RegExp(r'\b(' + _tradeAbbreviations.keys.join('|') + r')\b');

  // Single-pass decimal to fraction regex
  static final RegExp _decimalToFractionRegex = RegExp(
    r'(^|\s)(' + _decimalToFraction.keys.map(RegExp.escape).join('|') + r')(?=["\s]|inch|mm|$)',
  );

  // Quoted brand regex
  static final RegExp _quoteBrandRegex = RegExp(r'["\x27]([a-z0-9\s.]+?)["\x27]');
  static final RegExp _unitOrDigitRegex = RegExp(r'^(?:\d+|\d+/\d+|mm|inch|pcs)$');

  // Single-pass known brands regex (sorted by descending length so multi-word brands match first)
  static final RegExp _knownBrandsRegex = RegExp(
    r'\b(' + (_knownBrands.toList()..sort((a, b) => b.length.compareTo(a.length))).map(RegExp.escape).join('|') + r')\b',
  );

  // Material patterns
  static final List<(RegExp, String)> _materialPatterns = [
    (RegExp(r'\bss\s*316\b'), 'ss316'),
    (RegExp(r'\bss\s*304\b'), 'ss304'),
    (RegExp(r'\bcpvc\b'), 'cpvc'),
    (RegExp(r'\bupvc\b'), 'upvc'),
    (RegExp(r'\bpvc\b'), 'pvc'),
    (RegExp(r'\bfcs\b|\bwcb\b|\bcs\b'), 'cs'),
    (RegExp(r'\bsgi\b'), 'sgi'),
    (RegExp(r'\bci\b'), 'ci'),
    (RegExp(r'\bgi\b'), 'gi'),
    (RegExp(r'\bss\b'), 'ss'),
    (RegExp(r'\bms\b'), 'ms'),
    (RegExp(r'\bbz\b|\bbronze\b|\bbrass\b'), 'brass'),
    (RegExp(r'\bgm\b|\bgun\s*metal\b'), 'gunmetal'),
    (RegExp(r'\bsintered\b'), 'sintered'),
  ];

  static final RegExp _ibrRegex = RegExp(r'\bibr\b');

  static final RegExp _connFlanged = RegExp(r'\bf/e\b|\bflanged\b');
  static final RegExp _connScrewed = RegExp(r'\bs/e\b|\bscrewed\b');
  static final RegExp _connWelded = RegExp(r'\bwelded\b|\bw/e\b');

  static final RegExp _lengthUnitRegex = RegExp(r'\b(\d+(?:\.\d+)?)\s*(feet|foot|ft|mtr|mtrs|meter)\b');
  static final RegExp _matrix3Regex = RegExp(r'\b(\d+(?:\.\d+)?)\s*[*xX]\s*(\d+(?:\.\d+)?)\s*[*xX]\s*(\d+(?:\.\d+)?)\s*(?:mm)?\b');
  static final RegExp _matrix2Regex = RegExp(r'\b(\d+(?:\.\d+)?)\s*[*xX]\s*(\d+(?:\.\d+)?)\s*(?:mm)?\b');
  static final RegExp _fracRegex = RegExp(r'\b(?:\d+\s*[-]?\s*)?\d+/\d+\b|\b\d+(?:\.\d+)?(?=\s*(?:"|inch|in\b))\b');
  static final RegExp _decRegex = RegExp(r'\b\d+\.\d+\b');

  static final RegExp _cleanTokensPunctRegex = RegExp(r'["\x27`\-(),+&|*:\\]');
  static final RegExp _cleanTokensSpaceRegex = RegExp(r'\s+');

  static final RegExp _lockRegex = RegExp(r'\b(?:lock|brake)\b');
  static final RegExp _metallicRegex = RegExp(r'\b(?:metalic|metallic)\b');
  static final RegExp _gaugeRegex = RegExp(r'\b(\d+)\s*(?:g|gauge)\b');
  static final RegExp _pointerRegex = RegExp(r'\bpointer\b');

  /// Normalizes clerk typing variations, compound typos, and Busy prefixes
  static String normalizeClerkText(String text) {
    var s = text.toLowerCase().trim();

    s = s.replaceAll(_busyPrefixRegex, '');
    s = s.replaceAll(_busySuffixRegex, '');
    s = s.replaceAll(_busyOldPrefixRegex, '');

    s = s.replaceAll('“', '"').replaceAll('”', '"').replaceAll('’', "'");

    s = s
        .replaceAll('pinbar', 'pin bar')
        .replaceAll('ballvalve', 'ball valve')
        .replaceAll('gatevalve', 'gate valve')
        .replaceAll('globevalve', 'globe valve')
        .replaceAll('checkvalve', 'check valve')
        .replaceAll('nutbolt', 'nut bolt')
        .replaceAll('allenkey', 'allen key')
        .replaceAll('simless', 'seamless')
        .replaceAll('padistal', 'pedestal')
        .replaceAll('pedistal', 'pedestal')
        .replaceAll('saftey', 'safety')
        .replaceAll('sinthered', 'sintered')
        .replaceAll('stainer', 'strainer')
        .replaceAll('gurb', 'grub');

    // Single-pass industrial trade abbreviations
    s = s.replaceAllMapped(_tradeAbbrRegex, (m) => _tradeAbbreviations[m.group(1)] ?? m.group(0)!);

    // Single-pass decimal dimensions
    s = s.replaceAllMapped(_decimalToFractionRegex, (m) {
      final prefix = m.group(1) ?? '';
      final val = m.group(2) ?? '';
      final frac = _decimalToFraction[val] ?? val;
      return '$prefix$frac';
    });

    return s;
  }

  static String? _extractQuotedBrand(String text) {
    final quoteMatch = _quoteBrandRegex.firstMatch(text);
    if (quoteMatch != null) {
      var candidate = quoteMatch.group(1)!.trim();
      if (!_unitOrDigitRegex.hasMatch(candidate)) {
        if (_brandAliases.containsKey(candidate)) {
          candidate = _brandAliases[candidate]!;
        }
        final match = _knownBrandsRegex.firstMatch(candidate);
        if (match != null) return match.group(1);
        for (final b in _knownBrands) {
          if (candidate == b || candidate.contains(b)) return b;
        }
        if (candidate.length >= 2 && !candidate.contains(' ')) {
          return candidate;
        }
      }
    }
    return null;
  }

  /// Extracts manufacturer brand from quoted text or recognized brand names in Name, Alias, and Group
  static String? extractBrand(String normalizedName, String alias, String group) {
    final lowerName = normalizedName;
    final lowerAlias = alias.toLowerCase().trim();
    final lowerGroup = group.toLowerCase().trim();

    // 1. Quoted text in item name or alias e.g. "NBC", "GUNATIT", "LEO"
    final quoteCandidate = _extractQuotedBrand(lowerName) ?? _extractQuotedBrand(lowerAlias);
    if (quoteCandidate != null) {
      return quoteCandidate;
    }

    // 2. Direct match or known brands in alias
    if (lowerAlias.isNotEmpty) {
      var aCand = lowerAlias;
      if (_brandAliases.containsKey(aCand)) {
        aCand = _brandAliases[aCand]!;
      }
      final aliasMatch = _knownBrandsRegex.firstMatch(aCand);
      if (aliasMatch != null) return aliasMatch.group(1);
    }

    // 3. Check known brands in item name
    final nameMatch = _knownBrandsRegex.firstMatch(lowerName);
    if (nameMatch != null) return nameMatch.group(1);

    // 4. Check group words
    final grpMatch = _knownBrandsRegex.firstMatch(lowerGroup);
    if (grpMatch != null) return grpMatch.group(1);

    // 5. Standalone single-word alias (length 2-15) that is not purely numeric or stopword
    if (lowerAlias.isNotEmpty && !lowerAlias.contains(' ') && lowerAlias.length >= 2 && lowerAlias.length <= 15) {
      if (!_unitOrDigitRegex.hasMatch(lowerAlias) && !_stopWords.contains(lowerAlias)) {
        return lowerAlias;
      }
    }

    return null;
  }

  /// Extracts material grade (SS304, SS316, MS, CI, SGI, CS, Brass, PVC, etc.)
  static String? extractMaterial(String text) {
    for (final (rx, mat) in _materialPatterns) {
      if (rx.hasMatch(text)) return mat;
    }
    return null;
  }

  /// Detects Indian Boiler Regulations (IBR) certification
  static bool isIbr(String text) {
    return _ibrRegex.hasMatch(text);
  }

  /// Extracts valve & fitting end connections (Flanged vs Screwed vs Welded)
  static String? extractEndConnection(String text) {
    if (_connFlanged.hasMatch(text)) return 'flanged';
    if (_connScrewed.hasMatch(text)) return 'screwed';
    if (_connWelded.hasMatch(text)) return 'welded';
    return null;
  }

  /// Extracts high-level hardware category
  static String? extractHardwareType(String text) {
    for (final type in _hardwareTypes) {
      if (text.contains(type)) return type;
    }
    return null;
  }

  /// Extracts atomic dimensions, preserving fractions, decimals, units, and matrices
  static List<String> extractDimensions(String text) {
    final dims = <String>[];

    // Check for length with explicit units: 15 feet, 20 mtr, 50 ft
    final lengthUnitMatches = _lengthUnitRegex.allMatches(text);
    for (final m in lengthUnitMatches) {
      dims.add('${m.group(1)}${m.group(2)!.startsWith("f") ? "ft" : "m"}');
    }

    // Check for 3D matrix dimensions e.g. 28*34*45 or 8*7*6
    final matrix3Matches = _matrix3Regex.allMatches(text);
    for (final m in matrix3Matches) {
      dims.add('${m.group(1)}x${m.group(2)}x${m.group(3)}');
    }

    // Check for 2D matrix dimensions e.g. 72*9.5 or 44*11 (if not already matched by 3D)
    if (dims.isEmpty) {
      final matrix2Matches = _matrix2Regex.allMatches(text);
      for (final m in matrix2Matches) {
        dims.add('${m.group(1)}x${m.group(2)}');
      }
    }

    // Check for standard pipe/bolt fraction or inch dimensions: 1/2, 3/4, 1-1/2, 0.5, 0.75
    final fracMatches = _fracRegex.allMatches(text);
    for (final m in fracMatches) {
      var d = m.group(0)!.trim().replaceAll(' ', '-');
      if (_decimalToFraction.containsKey(d)) {
        d = _decimalToFraction[d]!;
      }
      dims.add(d);
    }

    // If no fraction found, check decimal like 0.5 or 0.75
    if (dims.isEmpty) {
      final decMatches = _decRegex.allMatches(text);
      for (final m in decMatches) {
        var d = m.group(0)!.trim();
        if (_decimalToFraction.containsKey(d)) {
          d = _decimalToFraction[d]!;
        }
        dims.add(d);
      }
    }

    dims.sort();
    return dims;
  }

  /// Extracts core normalized tokens, stripping punctuation and stopwords
  static Set<String> extractCoreTokens(String normalizedText, String? brand) {
    final clean = normalizedText
        .replaceAll(_cleanTokensPunctRegex, ' ')
        .replaceAll(_cleanTokensSpaceRegex, ' ')
        .trim();

    final tokens = clean.split(' ').where((t) {
      if (t.isEmpty) return false;
      if (_stopWords.contains(t)) return false;
      if (brand != null && (t == brand || t == '"$brand"')) return false;
      return true;
    }).toSet();

    return tokens;
  }

  /// Backwards-compatible tokenize method
  static List<String> tokenize(String name) {
    final norm = normalizeClerkText(name);
    return extractCoreTokens(norm, null).toList();
  }

  /// Backwards-compatible canonicalKey method
  static String canonicalKey(String name) {
    final tokens = tokenize(name);
    tokens.sort();
    return tokens.join(':');
  }

  /// Analyzes the full inventory and returns detected high-confidence duplicate pairs
  static List<DuplicateMatch> findDuplicates(
    List<ItemModel> items, {
    Set<String> dismissedPairKeys = const {},
  }) {
    if (items.length < 2) return [];

    final matches = <DuplicateMatch>[];
    final seenPairs = <String>{};

    // Pre-parse and index items
    final parsed = <String, Map<String, dynamic>>{};
    final Map<String, List<ItemModel>> bucketMap = {};

    for (final it in items) {
      final norm = normalizeClerkText(it.name);
      final brand = extractBrand(norm, it.alias, it.group);
      final material = extractMaterial(norm);
      final ibr = isIbr(norm);
      final endConn = extractEndConnection(norm);
      final hwType = extractHardwareType(norm);
      final dims = extractDimensions(norm);
      final tokens = extractCoreTokens(norm, brand);

      parsed[it.id] = {
        'norm': norm,
        'brand': brand,
        'material': material,
        'ibr': ibr,
        'endConn': endConn,
        'hwType': hwType,
        'dims': dims,
        'tokens': tokens,
        'cleanAlias': normalizeClerkText(it.alias),
        'hasLock': _lockRegex.hasMatch(norm),
        'hasMet': _metallicRegex.hasMatch(norm),
        'gauge': _gaugeRegex.firstMatch(norm)?.group(1),
        'hasPtr': _pointerRegex.hasMatch(norm),
      };

      // Ultra-fast bucketing: partition by brand, exact dimensions, and canonical tokens.
      // Mathematical property: for Jaccard >= 0.82 on typical catalog names (<= 4 tokens),
      // items MUST have identical token sets. For >= 5 tokens, 1-token drop sub-keys are generated.
      final brandKey = brand ?? '__nobrand__';
      final dimKey = dims.isNotEmpty ? dims.join('x') : 'nodim';
      final sortedTokens = tokens.toList()..sort();
      final tokenKey = sortedTokens.join(':');

      if (tokenKey.isNotEmpty) {
        bucketMap.putIfAbsent('$brandKey:$dimKey:$tokenKey', () => []).add(it);
      }

      if (sortedTokens.length >= 5) {
        for (int k = 0; k < sortedTokens.length; k++) {
          final sub = List<String>.from(sortedTokens)..removeAt(k);
          bucketMap.putIfAbsent('$brandKey:$dimKey:sub:${sub.join(":")}', () => []).add(it);
        }
      }

      if (it.alias.trim().isNotEmpty) {
        final aNorm = normalizeClerkText(it.alias);
        final aTokens = extractCoreTokens(aNorm, brand).toList()..sort();
        final aKey = aTokens.join(':');
        if (aKey.isNotEmpty && aKey != tokenKey) {
          bucketMap.putIfAbsent('$brandKey:$dimKey:$aKey', () => []).add(it);
        }
      }
    }

    for (final entry in bucketMap.entries) {
      final bItems = entry.value;
      if (bItems.length < 2) continue;

      for (int i = 0; i < bItems.length; i++) {
        for (int j = i + 1; j < bItems.length; j++) {
          final a = bItems[i];
          final b = bItems[j];
          if (a.id == b.id) continue;

          final pKey = [a.id, b.id]..sort();
          final keyStr = pKey.join('_');
          if (seenPairs.contains(keyStr) || dismissedPairKeys.contains(keyStr)) {
            continue;
          }
          seenPairs.add(keyStr);

          final pa = parsed[a.id]!;
          final pb = parsed[b.id]!;

          // 1. STRICT BRAND INTEGRITY GUARD (Checked across Name, Alias, and Group)
          // If brands differ (including branded vs unbranded), NEVER merge
          final brandA = pa['brand'] as String?;
          final brandB = pb['brand'] as String?;
          if (brandA != brandB) {
            continue;
          }

          // 1b. ALIAS CONFLICT GUARD
          // If both items have non-empty aliases, they must be compatible
          final cleanAliasA = pa['cleanAlias'] as String;
          final cleanAliasB = pb['cleanAlias'] as String;
          if (cleanAliasA.isNotEmpty && cleanAliasB.isNotEmpty) {
            final isAliasEqual = cleanAliasA == cleanAliasB;
            final isAliasSubset = cleanAliasA.contains(cleanAliasB) || cleanAliasB.contains(cleanAliasA);
            final isCrossA = cleanAliasA.contains(pb['norm']) || cleanAliasB.contains(pa['norm']);
            if (!isAliasEqual && !isAliasSubset && !isCrossA) {
              // Conflicting model codes or brands in alias (e.g. "AK-1" vs "AK-2", "VA-111" vs "VA 3", "NBC" vs "SKF")
              continue;
            }
          }

          // 2. MATERIAL CONFLICT GUARD
          final matA = pa['material'] as String?;
          final matB = pb['material'] as String?;
          if (matA != null && matB != null && matA != matB) {
            continue;
          }

          // 3. IBR CERTIFICATION GUARD
          final ibrA = pa['ibr'] as bool;
          final ibrB = pb['ibr'] as bool;
          if (ibrA != ibrB) {
            continue;
          }

          // 4. END CONNECTION GUARD
          final connA = pa['endConn'] as String?;
          final connB = pb['endConn'] as String?;
          if (connA != null && connB != null && connA != connB) {
            continue;
          }

          // 5. HARDWARE TYPE GUARD
          final typeA = pa['hwType'] as String?;
          final typeB = pb['hwType'] as String?;
          if (typeA != null && typeB != null && typeA != typeB) {
            continue;
          }

          // 5b. FUNCTIONAL FEATURE GUARDS (O(1) pre-computed checks, zero regex execution)
          if (pa['hasLock'] != pb['hasLock']) continue;
          if (pa['hasMet'] != pb['hasMet']) continue;
          if (pa['gauge'] != pb['gauge']) continue;
          if (pa['hasPtr'] != pb['hasPtr']) continue;

          // 6. DIMENSION GUARD: Dimension lists must match exactly
          final dimsA = pa['dims'] as List<String>;
          final dimsB = pb['dims'] as List<String>;
          if (dimsA.length != dimsB.length) continue;

          bool dimsMatch = true;
          for (int k = 0; k < dimsA.length; k++) {
            if (dimsA[k] != dimsB[k]) {
              dimsMatch = false;
              break;
            }
          }
          if (!dimsMatch) continue;

          // 7. CORE TOKEN SIMILARITY
          final tokensA = pa['tokens'] as Set<String>;
          final tokensB = pb['tokens'] as Set<String>;
          if (tokensA.isEmpty || tokensB.isEmpty) continue;

          final inter = tokensA.intersection(tokensB).length;
          final union = tokensA.union(tokensB).length;
          if (union == 0) continue;

          final jaccard = inter / union;
          final isExactAnagram = tokensA.length == tokensB.length && inter == tokensA.length;

          // Cross-alias check
          final normA = pa['norm'] as String;
          final normB = pb['norm'] as String;
          final isCrossAlias = (cleanAliasA.isNotEmpty && cleanAliasA.contains(normB)) ||
              (cleanAliasB.isNotEmpty && cleanAliasB.contains(normA));

          // If no dimensions exist on either item, be extra strict (require >= 0.88 jaccard and >= 2 tokens)
          if (dimsA.isEmpty) {
            if (tokensA.length < 2 || tokensB.length < 2) continue;
            if (!isExactAnagram && !isCrossAlias && jaccard < 0.88) continue;
          }

          if (isExactAnagram || jaccard >= 0.82 || isCrossAlias) {
            seenPairs.add(keyStr);

            String reason;
            DuplicateMatchLevel level;
            double score;

            if (isCrossAlias) {
              level = DuplicateMatchLevel.high;
              score = 0.95;
              reason = 'Cross-Alias Match (Linked in Description)';
            } else if (isExactAnagram) {
              level = DuplicateMatchLevel.exact;
              score = 1.0;
              if (a.name.toLowerCase().trim() == b.name.toLowerCase().trim()) {
                reason = 'Identical Names (Duplicate Busy Entries)';
              } else if (brandA == brandB && brandA != null) {
                reason = 'Same Brand & Specs, Words Reordered';
              } else {
                reason = 'Exact Normalized Spec & Dimensions';
              }
            } else {
              level = DuplicateMatchLevel.high;
              score = jaccard;
              reason = 'Matching Brand, Material & Dimensions with Typo/Variant';
            }

            final primary = (a.stock >= b.stock) ? a : b;
            final duplicate = (a.stock >= b.stock) ? b : a;

            matches.add(
              DuplicateMatch(
                primary: primary,
                duplicate: duplicate,
                similarity: score,
                level: level,
                reason: reason,
              ),
            );
          }
        }
      }
    }

    // Sort: Exact matches and Split Stock items first
    matches.sort((a, b) {
      if (a.level != b.level) {
        return a.level.index.compareTo(b.level.index);
      }
      if (a.isSplitStock != b.isSplitStock) {
        return a.isSplitStock ? -1 : 1;
      }
      return b.combinedStock.compareTo(a.combinedStock);
    });

    return matches;
  }

  /// Calculates summary statistics for detected duplicate pairs
  static CatalogCleanSummary summarize(List<DuplicateMatch> matches) {
    int exactCount = 0;
    int highCount = 0;
    int splitStockCount = 0;
    double totalSplitStockUnits = 0.0;

    for (final m in matches) {
      if (m.level == DuplicateMatchLevel.exact) exactCount++;
      if (m.level == DuplicateMatchLevel.high) highCount++;
      if (m.isSplitStock) {
        splitStockCount++;
        totalSplitStockUnits += m.duplicate.stock;
      }
    }

    return CatalogCleanSummary(
      totalDuplicates: matches.length,
      exactCount: exactCount,
      highCount: highCount,
      splitStockCount: splitStockCount,
      totalSplitStockUnits: totalSplitStockUnits,
    );
  }

  /// Identifies items with positive stock that have had zero dispatches
  /// over the specified idle window (e.g. 60, 90, 180 days).
  static List<DeadStockItem> findDeadStock(
    List<ItemModel> items,
    List<StockLogModel> logs, {
    int minIdleDays = 90,
  }) {
    final now = DateTime.now();
    final cutoff = now.subtract(Duration(days: minIdleDays));

    // Map each item to its latest outflow/dispatch timestamp
    final Map<String, DateTime> latestOutflowMap = {};

    for (final log in logs) {
      final isOutflow = log.change < 0 ||
          log.action.toLowerCase().contains('out') ||
          log.action.toLowerCase().contains('dispatch') ||
          log.action.toLowerCase().contains('remove');

      if (isOutflow) {
        final existing = latestOutflowMap[log.itemId];
        if (existing == null || log.timestamp.isAfter(existing)) {
          latestOutflowMap[log.itemId] = log.timestamp;
        }
      }
    }

    final deadItems = <DeadStockItem>[];

    for (final item in items) {
      if (item.stock <= 0) continue;

      final lastOutflow = latestOutflowMap[item.id];
      bool isDead = false;
      int idleDays = minIdleDays;

      if (lastOutflow == null) {
        // No recorded outflow ever in system logs
        isDead = true;
        idleDays = minIdleDays + 30;
      } else if (lastOutflow.isBefore(cutoff)) {
        isDead = true;
        idleDays = now.difference(lastOutflow).inDays;
      }

      if (isDead) {
        final cleanMrp = item.mrp.replaceAll(RegExp(r'[^0-9.]'), '');
        final mrpValue = double.tryParse(cleanMrp) ?? 0.0;
        final tiedUpValue = item.stock * mrpValue;

        deadItems.add(
          DeadStockItem(
            item: item,
            idleDays: idleDays,
            tiedUpValue: tiedUpValue,
            lastDispatchedDate: lastOutflow,
          ),
        );
      }
    }

    // Sort by highest tied up capital first
    deadItems.sort((a, b) => b.tiedUpValue.compareTo(a.tiedUpValue));

    return deadItems;
  }

  /// Calculates summary statistics for dead/slow-moving inventory
  static DeadStockSummary summarizeDeadStock(List<DeadStockItem> items) {
    double totalUnits = 0.0;
    double totalCapital = 0.0;

    for (final it in items) {
      totalUnits += it.item.stock;
      totalCapital += it.tiedUpValue;
    }

    return DeadStockSummary(
      totalDeadSkus: items.length,
      totalIdleUnits: totalUnits,
      totalTiedUpCapital: totalCapital,
    );
  }

  /// Levenshtein distance between two strings
  static int levenshteinDistance(String s, String t) {
    if (s == t) return 0;
    if (s.isEmpty) return t.length;
    if (t.isEmpty) return s.length;

    List<int> v0 = List<int>.filled(t.length + 1, 0);
    List<int> v1 = List<int>.filled(t.length + 1, 0);

    for (int i = 0; i <= t.length; i++) {
      v0[i] = i;
    }

    for (int i = 0; i < s.length; i++) {
      v1[0] = i + 1;
      for (int j = 0; j < t.length; j++) {
        final cost = (s.codeUnitAt(i) == t.codeUnitAt(j)) ? 0 : 1;
        v1[j + 1] = [
          v1[j] + 1,
          v0[j + 1] + 1,
          v0[j] + cost,
        ].reduce((a, b) => a < b ? a : b);
      }
      for (int j = 0; j <= t.length; j++) {
        v0[j] = v1[j];
      }
    }
    return v1[t.length];
  }

  /// Fuzzy token similarity ratio (1.0 = identical, 0.0 = completely different)
  static double tokenSimilarity(String a, String b) {
    if (a == b) return 1.0;
    if (a.isEmpty || b.isEmpty) return 0.0;
    final maxLen = a.length > b.length ? a.length : b.length;
    final dist = levenshteinDistance(a, b);
    return 1.0 - (dist / maxLen);
  }
}
