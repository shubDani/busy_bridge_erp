import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../models/models.dart';

class SupplierDirectoryService {
  static final SupplierDirectoryService _instance = SupplierDirectoryService._internal();
  factory SupplierDirectoryService() => _instance;

  File? _file;
  List<SupplierModel> _suppliers = [];
  final _suppliersController = StreamController<List<SupplierModel>>.broadcast();
  bool _initialized = false;
  Completer<void>? _initCompleter;

  SupplierDirectoryService._internal() {
    _ensureInitialized();
  }

  Stream<List<SupplierModel>> get suppliersStream async* {
    await _ensureInitialized();
    yield List.unmodifiable(_suppliers);
    yield* _suppliersController.stream;
  }

  List<SupplierModel> get allSuppliers {
    _ensureInitialized();
    return List.unmodifiable(_suppliers);
  }

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    if (_initCompleter != null) return _initCompleter!.future;

    _initCompleter = Completer<void>();
    try {
      final dir = await getApplicationDocumentsDirectory();
      _file = File('${dir.path}/suppliers_directory.json');

      if (await _file!.exists()) {
        final str = await _file!.readAsString();
        if (str.trim().isNotEmpty) {
          final List decoded = jsonDecode(str);
          _suppliers = decoded
              .map<SupplierModel>((e) => SupplierModel.fromMap(Map<String, dynamic>.from(e as Map)))
              .toList();
        }
      }

      // Seed default industrial vendors if empty
      if (_suppliers.isEmpty) {
        _suppliers = [
          SupplierModel(
            id: 'sup_1',
            name: 'Contact A',
            companyName: 'National Bearing & Hardware Corp',
            phone: '+919800000001',
            category: 'BEARING',
            notes: 'Primary distributor for NBC & SKF bearings. 30 days credit.',
          ),
          SupplierModel(
            id: 'sup_2',
            name: 'Contact B',
            companyName: 'Metro Valve & Fittings Agency',
            phone: '+919800000002',
            category: 'G.M. VALVES',
            notes: 'Deals in IBR & Non-IBR Ball, Gate, and Globe valves.',
          ),
          SupplierModel(
            id: 'sup_3',
            name: 'Contact C',
            companyName: 'Apex Industrial Fasteners & Bolts',
            phone: '+919800000003',
            category: 'BOLTS & NUTS',
            notes: 'HT and MS Hex bolts, Allen keys, and pin bars.',
          ),
          SupplierModel(
            id: 'sup_4',
            name: 'Contact D',
            companyName: 'Standard Mill Store & Hardware',
            phone: '+919800000004',
            category: 'General Hardware',
            notes: 'Steam hoses, rubber packing, and pipe fittings.',
          ),
        ];
        await _saveToDisk();
      }

      _suppliers.sort((a, b) => b.lastUsedAt.compareTo(a.lastUsedAt));
      _initialized = true;
      _initCompleter!.complete();
      _suppliersController.add(List.from(_suppliers));
    } catch (e) {
      debugPrint('Error initializing suppliers directory: $e');
      _initialized = true;
      _initCompleter!.complete();
    }
  }

  Future<void> _saveToDisk() async {
    if (_file != null) {
      try {
        final jsonStr = jsonEncode(_suppliers.map((e) => e.toMap()).toList());
        await _file!.writeAsString(jsonStr, flush: true);
      } catch (e) {
        debugPrint('Error saving suppliers directory: $e');
      }
    }
    _suppliersController.add(List.from(_suppliers));
  }

  /// Remembers or updates a supplier contact in persistent storage
  Future<SupplierModel> rememberSupplier({
    required String name,
    required String phone,
    String companyName = '',
    String category = 'General Hardware',
    String notes = '',
  }) async {
    await _ensureInitialized();
    final cleanPhoneNum = phone.replaceAll(RegExp(r'[^0-9+]'), '').trim();

    // Check by clean phone or exact name
    int idx = _suppliers.indexWhere((s) {
      final sPhone = s.phone.replaceAll(RegExp(r'[^0-9+]'), '').trim();
      return (sPhone.isNotEmpty && sPhone == cleanPhoneNum) ||
          s.name.trim().toLowerCase() == name.trim().toLowerCase();
    });

    final updated = SupplierModel(
      id: idx != -1 ? _suppliers[idx].id : 'sup_${DateTime.now().millisecondsSinceEpoch}',
      name: name.trim(),
      phone: phone.trim(),
      companyName: companyName.trim().isNotEmpty
          ? companyName.trim()
          : (idx != -1 ? _suppliers[idx].companyName : ''),
      category: category.trim().isNotEmpty
          ? category.trim()
          : (idx != -1 ? _suppliers[idx].category : 'General Hardware'),
      notes: notes.trim().isNotEmpty ? notes.trim() : (idx != -1 ? _suppliers[idx].notes : ''),
      lastUsedAt: DateTime.now(),
    );

    if (idx != -1) {
      _suppliers[idx] = updated;
    } else {
      _suppliers.insert(0, updated);
    }

    _suppliers.sort((a, b) => b.lastUsedAt.compareTo(a.lastUsedAt));
    await _saveToDisk();
    return updated;
  }

  Future<void> deleteSupplier(String id) async {
    await _ensureInitialized();
    _suppliers.removeWhere((s) => s.id == id);
    await _saveToDisk();
  }

  List<SupplierModel> search(String query) {
    if (query.trim().isEmpty) return allSuppliers;
    final q = query.toLowerCase().trim();
    return _suppliers.where((s) {
      return s.name.toLowerCase().contains(q) ||
          s.companyName.toLowerCase().contains(q) ||
          s.phone.contains(q) ||
          s.category.toLowerCase().contains(q);
    }).toList();
  }
}

