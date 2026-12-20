import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../utils/responsive_layout.dart';
import '../../models/models.dart';
import '../../services/party_bill_pdf_service.dart';
import '../../services/party_ledger_service.dart';
import '../../services/supabase_service.dart';
import '../../services/app_theme_service.dart';
import '../../services/busy_sql_sync_service.dart';

class PartyLedgerScreen extends StatefulWidget {
  final String? initialPartyName;
  final String? initialVoucherNo;

  const PartyLedgerScreen({
    super.key,
    this.initialPartyName,
    this.initialVoucherNo,
  });

  @override
  State<PartyLedgerScreen> createState() => _PartyLedgerScreenState();
}

class _PartyLedgerScreenState extends State<PartyLedgerScreen> {
  final PartyLedgerService _ledgerService = PartyLedgerService();
  final SupabaseService _supabaseService = SupabaseService();

  final TextEditingController _searchPartyCtrl = TextEditingController();
  final TextEditingController _searchVoucherCtrl = TextEditingController();
  Timer? _partySearchDebounceTimer;
  Timer? _voucherSearchDebounceTimer;

  List<PartySummary> _allParties = [];
  List<PartySummary> _parties = [];
  PartySummary? _selectedParty;
  
  // Reconstructed party document collections
  List<PartyBill> _partyInvoices = [];
  List<PartyBill> _partyReturns = [];
  List<PartyBill> _partyChallans = [];
  PartyStatementResult? _statementResult;

  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _partySidebarCollapsed = false;
  bool _kpiSummaryExpanded = false; // Collapsed by default to maximize vertical screen space for the ledger
  String _partyFilterType = 'All'; // 'All', 'Customer', 'Supplier'
  
  // 4 Main Tabs: 0: Invoices, 1: Sale Returns, 2: Delivery Challans, 3: Account Ledger
  int _selectedMainTab = 3; // Defaults to Account Ledger (or user can switch to Invoices, Returns, Challans)
  
  // Independent Tab Date Filters
  late String _invDateFilterKey;
  DateTime? _invCustomFrom;
  DateTime? _invCustomTo;

  late String _retDateFilterKey;
  DateTime? _retCustomFrom;
  DateTime? _retCustomTo;

  late String _chalDateFilterKey;
  DateTime? _chalCustomFrom;
  DateTime? _chalCustomTo;

  late String _ledgerDateFilterKey;
  DateTime? _ledgerCustomFrom;
  DateTime? _ledgerCustomTo;

  // Sub-filters for tabs
  String _invoiceSeriesFilter = 'All'; // 'All', 'Main', 'Amazon', 'Flipkart', 'Toolsvilla', etc.
  String _returnSeriesFilter = 'All'; // 'All', 'Main Return', 'Online Ret'
  String _challanSeriesFilter = 'All'; // 'All', 'Challan', 'Direct'
  String _chalStatusFilter = 'All'; // 'All', 'Pending', 'Billed'
  String _ledgerTypeFilter = 'All'; // 'All', 'Sale', 'Rcpt', 'SlRt', 'Purc', 'Jour'

  // Catalog Item Filter across entire software catalog
  String? _selectedCatalogItemName;

  bool _sortNewestFirst = true;

  // Controls item details collapse/expansion across ledger entries and voucher cards
  final Set<String> _expandedVoucherKeys = {};

  String _voucherKey(PartyBill bill) =>
      bill.id.isNotEmpty ? bill.id : '${bill.voucherType}_${bill.voucherNo}';

  bool _isVoucherExpanded(PartyBill bill, {bool hasMatchedItem = false}) {
    if (hasMatchedItem) return true;
    return _expandedVoucherKeys.contains(_voucherKey(bill));
  }

  void _toggleVoucherExpanded(PartyBill bill) {
    final key = _voucherKey(bill);
    setState(() {
      if (_expandedVoucherKeys.contains(key)) {
        _expandedVoucherKeys.remove(key);
      } else {
        _expandedVoucherKeys.add(key);
      }
    });
  }

  // Master Raw Collections for Current Party
  List<PartyBill> _allPartyInvoices = [];
  List<PartyBill> _allPartyReturns = [];
  List<PartyBill> _allPartyChallans = [];
  List<PartyLedgerEntry> _allLedgerEntries = [];
  double _baseOpeningBalance = 0.0;
  bool _isStatementPendingCloudSync = false;

  // Realtime Cloud Subscriptions
  StreamSubscription<String>? _statementRealtimeSub;
  StreamSubscription<void>? _directoryRealtimeSub;

  // Financial Year & Date Range Filters
  late final List<FinancialYear> _availableFYears;

  final NumberFormat _currency = NumberFormat('#,##,##0.00', 'en_IN');
  final DateFormat _dateFormat = DateFormat('dd-MMM-yyyy');

  @override
  void initState() {
    super.initState();
    AppThemeService().modeNotifier.addListener(_onThemeChanged);
    _availableFYears = FinancialYear.getAvailableFinancialYears(pastYears: 5);
    final defaultFyKey = 'FY_${_availableFYears.first.shortName}';
    _invDateFilterKey = defaultFyKey;
    _retDateFilterKey = defaultFyKey;
    _chalDateFilterKey = 'ALL_TIME'; // All Delivery Challans visible by default
    _ledgerDateFilterKey = defaultFyKey;
    _loadData();

    _statementRealtimeSub = _ledgerService.onPartyStatementUpdated.listen((safeKey) {
      if (!mounted || _selectedParty == null) return;
      if (_ledgerService.safePartyStorageKey(_selectedParty!.partyName) == safeKey) {
        _refreshDocumentsForCurrentParty();
      }
    });

    _directoryRealtimeSub = _ledgerService.onPartyDirectoryUpdated.listen((_) {
      if (!mounted) return;
      _ledgerService.fetchLiveBusyParties().then((fresh) {
        if (!mounted || fresh.isEmpty) return;
        setState(() {
          _allParties = fresh;
          _filterPartiesList();
          if (_selectedParty != null) {
            final freshMatch = fresh.where((p) => p.partyName == _selectedParty!.partyName).firstOrNull;
            if (freshMatch != null) {
              _selectedParty = freshMatch;
              if (_allLedgerEntries.isEmpty) {
                _baseOpeningBalance = freshMatch.netBalance;
              }
            }
          }
        });
      });
    });
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  void _onPartySearchChanged() {
    _partySearchDebounceTimer?.cancel();
    _partySearchDebounceTimer = Timer(const Duration(milliseconds: 140), () {
      if (mounted) _filterPartiesList();
    });
  }

  void _onVoucherSearchChanged() {
    _voucherSearchDebounceTimer?.cancel();
    _voucherSearchDebounceTimer = Timer(const Duration(milliseconds: 140), () {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _statementRealtimeSub?.cancel();
    _directoryRealtimeSub?.cancel();
    _partySearchDebounceTimer?.cancel();
    _voucherSearchDebounceTimer?.cancel();
    AppThemeService().modeNotifier.removeListener(_onThemeChanged);
    _searchPartyCtrl.dispose();
    _searchVoucherCtrl.dispose();
    super.dispose();
  }

  (DateTime?, DateTime?, String) _resolveDateRange(String key, DateTime? customFrom, DateTime? customTo) {
    if (key.startsWith('FY_')) {
      final shortName = key.substring(3);
      final fy = _availableFYears.where((f) => f.shortName == shortName).firstOrNull ?? _availableFYears.first;
      return (fy.startDate, fy.endDate, fy.label);
    } else if (key == 'THIS_MONTH') {
      final now = DateTime.now();
      final from = DateTime(now.year, now.month, 1);
      final to = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
      return (from, to, 'This Month (${DateFormat('MMMM yyyy').format(now)})');
    } else if (key == 'LAST_30_DAYS') {
      final now = DateTime.now();
      final from = now.subtract(const Duration(days: 30));
      return (from, now, 'Last 30 Days');
    } else if (key == 'CUSTOM' && customFrom != null && customTo != null) {
      return (
        customFrom,
        DateTime(customTo.year, customTo.month, customTo.day, 23, 59, 59),
        '${_dateFormat.format(customFrom)} to ${_dateFormat.format(customTo)}'
      );
    }
    // All Time
    return (null, null, 'All Time History');
  }

  (DateTime?, DateTime?, String) _resolveActiveDateRange() {
    if (_selectedMainTab == 0) {
      return _resolveDateRange(_invDateFilterKey, _invCustomFrom, _invCustomTo);
    } else if (_selectedMainTab == 1) {
      return _resolveDateRange(_retDateFilterKey, _retCustomFrom, _retCustomTo);
    } else if (_selectedMainTab == 2) {
      return _resolveDateRange(_chalDateFilterKey, _chalCustomFrom, _chalCustomTo);
    } else {
      return _resolveDateRange(_ledgerDateFilterKey, _ledgerCustomFrom, _ledgerCustomTo);
    }
  }

  List<PartyBill> _filterBillsByDate(List<PartyBill> bills, DateTime? from, DateTime? to) {
    if (from == null && to == null) return bills;
    return bills.where((b) {
      if (from != null && b.date.isBefore(from)) return false;
      if (to != null && b.date.isAfter(to)) return false;
      return true;
    }).toList();
  }

  PartyStatementResult _computeStatementForRange(DateTime? from, DateTime? to) {
    if (_allLedgerEntries.isEmpty) {
      final effectiveBal = _baseOpeningBalance != 0.0
          ? _baseOpeningBalance
          : (_selectedParty?.netBalance ?? 0.0);
      return _statementResult ??
          PartyStatementResult(
            partyName: _selectedParty?.partyName ?? '',
            openingBalance: effectiveBal,
            entries: [],
            totalDebit: 0,
            totalCredit: 0,
            closingBalance: effectiveBal,
            fromDate: from,
            toDate: to,
          );
    }

    final sorted = List<PartyLedgerEntry>.from(_allLedgerEntries)
      ..sort((a, b) => a.date.compareTo(b.date));

    // Calculate opening balance before `from` date
    double opBal = _baseOpeningBalance;
    for (final e in sorted) {
      if (from != null && e.date.isBefore(from)) {
        opBal += (e.debit - e.credit);
      }
    }

    final List<PartyLedgerEntry> filtered = [];
    if (opBal != 0.0 || from != null) {
      filtered.add(
        PartyLedgerEntry(
          date: from ?? DateTime(2026, 4, 1),
          voucherNo: '-',
          voucherType: 'OPENING',
          series: 'Opening Balance',
          particulars: 'Opening Balance b/f',
          debit: opBal > 0 ? opBal : 0.0,
          credit: opBal < 0 ? opBal.abs() : 0.0,
          balance: opBal,
          isOpeningBalance: true,
        ),
      );
    }

    double totalDeb = 0.0;
    double totalCrd = 0.0;
    double running = opBal;

    for (final e in sorted) {
      if (from != null && e.date.isBefore(from)) continue;
      if (to != null && e.date.isAfter(to)) continue;

      totalDeb += e.debit;
      totalCrd += e.credit;
      running += (e.debit - e.credit);

      filtered.add(e.copyWith(balance: running));
    }

    return PartyStatementResult(
      partyName: _selectedParty?.partyName ?? '',
      openingBalance: opBal,
      entries: filtered,
      totalDebit: totalDeb,
      totalCredit: totalCrd,
      closingBalance: running,
      fromDate: from,
      toDate: to,
    );
  }

  void _applyTabFilters() {
    final (invFrom, invTo, _) = _resolveDateRange(_invDateFilterKey, _invCustomFrom, _invCustomTo);
    final (retFrom, retTo, _) = _resolveDateRange(_retDateFilterKey, _retCustomFrom, _retCustomTo);
    final (chalFrom, chalTo, _) = _resolveDateRange(_chalDateFilterKey, _chalCustomFrom, _chalCustomTo);
    final (ledFrom, ledTo, _) = _resolveDateRange(_ledgerDateFilterKey, _ledgerCustomFrom, _ledgerCustomTo);

    _partyInvoices = _filterBillsByDate(_allPartyInvoices, invFrom, invTo);
    _partyReturns = _filterBillsByDate(_allPartyReturns, retFrom, retTo);
    _partyChallans = _filterBillsByDate(_allPartyChallans, chalFrom, chalTo);
    _statementResult = _computeStatementForRange(ledFrom, ledTo);
  }

  static const Set<String> _knownPartyTypes = {
    'Customer', 'Supplier', 'Bank', 'Transport', 'Expense', 'Salary', 'Sarafi',
  };

  void _filterPartiesList() {
    final q = _searchPartyCtrl.text.trim().toLowerCase();
    setState(() {
      _parties = _allParties.where((p) {
        if (_partyFilterType != 'All') {
          if (_partyFilterType == 'Expense') {
            if (p.partyType != 'Expense' && p.partyType != 'Salary' && p.partyType != 'Sarafi') {
              return false;
            }
          } else if (_partyFilterType == 'Other') {
            if (_knownPartyTypes.contains(p.partyType)) return false;
          } else if (p.partyType != _partyFilterType) {
            return false;
          }
        }
        if (q.isNotEmpty &&
            !p.partyNameLower.contains(q) &&
            !p.groupNameLower.contains(q) &&
            !p.phone.contains(q) &&
            !p.gstinLower.contains(q)) {
          return false;
        }
        return true;
      }).toList();
    });
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    
    try {
      // First attempt to load all 2,650+ BUSY accounts (Buyers, Suppliers, Transport, Expenses, Journals)
      final liveParties = await _ledgerService.fetchLiveBusyParties().timeout(
        const Duration(seconds: 8),
        onTimeout: () => [],
      );
      if (liveParties.isNotEmpty) {
        _allParties = liveParties;
      } else {
        final logs = _supabaseService.allLogs;
        _allParties = _ledgerService.getParties(
          logs: logs,
          query: '',
          filterType: 'All',
        );
      }
      if (!mounted) return;
      _filterPartiesList();

      PartySummary? currentSelected = _selectedParty;
      if (widget.initialPartyName != null && currentSelected == null) {
        currentSelected = _allParties
            .where((p) => p.partyName.toLowerCase() == widget.initialPartyName!.toLowerCase())
            .firstOrNull;
      }
      currentSelected ??= _parties.isNotEmpty ? _parties.first : null;

      if (currentSelected != null) {
        final pName = currentSelected.partyName;

        // Direct query from BUSY SQL Server first for 100% exact parity
        final liveResult = await _ledgerService.fetchLiveBusyPartyData(
          pName,
        ).timeout(
          const Duration(seconds: 15),
          onTimeout: () => null,
        );

        if (!mounted) return;

        if (liveResult != null && liveResult.success) {
          _isStatementPendingCloudSync = false;
          _allPartyInvoices = liveResult.invoices;
          _allPartyReturns = liveResult.returns;
          _allPartyChallans = liveResult.challans;
          _allLedgerEntries = liveResult.statementResult.entries.where((e) => !e.isOpeningBalance).toList();
          _baseOpeningBalance = liveResult.openingBalance;

          currentSelected = PartySummary(
            partyName: currentSelected.partyName,
            partyType: currentSelected.partyType,
            groupName: currentSelected.groupName,
            phone: currentSelected.phone.isNotEmpty ? currentSelected.phone : liveResult.partyPhone,
            address: currentSelected.address.isNotEmpty ? currentSelected.address : liveResult.partyAddress,
            gstin: currentSelected.gstin.isNotEmpty ? currentSelected.gstin : liveResult.partyGstin,
            totalBills: liveResult.invoices.length,
            totalDebit: liveResult.totalDebit,
            totalCredit: liveResult.totalCredit,
            netBalance: liveResult.closingBalance,
            lastTransactionDate: currentSelected.lastTransactionDate,
          );
        } else {
          if (!Platform.isWindows) {
            _isStatementPendingCloudSync = true;
            _allPartyInvoices = [];
            _allPartyReturns = [];
            _allPartyChallans = [];
            _allLedgerEntries = [];
            _baseOpeningBalance = currentSelected.netBalance;
          } else {
            _isStatementPendingCloudSync = false;
            final localLogs = _supabaseService.allLogs;
            _allPartyInvoices = _ledgerService.getPartyInvoices(pName, logs: localLogs);
            _allPartyReturns = _ledgerService.getPartyReturns(pName, logs: localLogs);
            _allPartyChallans = _ledgerService.getPartyChallans(pName, logs: localLogs);
            final st = _ledgerService.getPartyStatementResult(pName, logs: localLogs);
            _allLedgerEntries = st.entries.where((e) => !e.isOpeningBalance).toList();
            if (currentSelected.netBalance != 0.0 && st.entries.isEmpty) {
              _baseOpeningBalance = currentSelected.netBalance;
            } else {
              _baseOpeningBalance = st.openingBalance != 0.0 ? st.openingBalance : currentSelected.netBalance;
            }
          }
        }
      }

      _selectedParty = currentSelected;
      _applyTabFilters();

      // If an initial voucher was requested, automatically pop open that bill
      if (widget.initialVoucherNo != null) {
        final allDocs = [..._allPartyInvoices, ..._allPartyReturns, ..._allPartyChallans];
        final match = allDocs.where((e) => e.voucherNo == widget.initialVoucherNo).firstOrNull;
        if (match != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _openBillModal(match);
          });
        }
      }
    } catch (e, stack) {
      debugPrint('PartyLedgerScreen _loadData error: $e\n$stack');
      if (_allParties.isEmpty) {
        final logs = _supabaseService.allLogs;
        _allParties = _ledgerService.getParties(logs: logs, query: '', filterType: 'All');
        _filterPartiesList();
        _selectedParty ??= _parties.isNotEmpty ? _parties.first : null;
        if (_selectedParty != null) {
          final pName = _selectedParty!.partyName;
          if (!Platform.isWindows) {
            _isStatementPendingCloudSync = true;
            _allPartyInvoices = [];
            _allPartyReturns = [];
            _allPartyChallans = [];
            _allLedgerEntries = [];
            _baseOpeningBalance = _selectedParty!.netBalance;
          } else {
            _isStatementPendingCloudSync = false;
            _allPartyInvoices = _ledgerService.getPartyInvoices(pName, logs: logs);
            _allPartyReturns = _ledgerService.getPartyReturns(pName, logs: logs);
            _allPartyChallans = _ledgerService.getPartyChallans(pName, logs: logs);
            final st = _ledgerService.getPartyStatementResult(pName, logs: logs);
            _allLedgerEntries = st.entries.where((e) => !e.isOpeningBalance).toList();
            _baseOpeningBalance = st.openingBalance != 0.0 ? st.openingBalance : _selectedParty!.netBalance;
          }
          _applyTabFilters();
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _onSelectParty(PartySummary party) {
    if (_selectedParty?.partyName == party.partyName) return;
    setState(() {
      _selectedParty = party;
      _expandedVoucherKeys.clear();
      // Immediately reset previous party's entries to prevent visual bleeding
      _allPartyInvoices = [];
      _allPartyReturns = [];
      _allPartyChallans = [];
      _allLedgerEntries = [];
      _statementResult = null;
      _baseOpeningBalance = party.netBalance;
      _isStatementPendingCloudSync = false;
    });
    _applyTabFilters();
    _refreshDocumentsForCurrentParty();
  }

  Future<void> _refreshDocumentsForCurrentParty({bool forceRefresh = false}) async {
    if (_selectedParty == null) return;
    final pName = _selectedParty!.partyName;
    final logs = _supabaseService.allLogs;

    setState(() => _isRefreshing = true);

    try {
      final liveResult = await _ledgerService.fetchLiveBusyPartyData(
        pName,
        forceRefresh: forceRefresh,
      ).timeout(
        const Duration(seconds: 15),
        onTimeout: () => null,
      );

      if (!mounted || _selectedParty?.partyName != pName) return;

      if (liveResult != null && liveResult.success) {
        _isStatementPendingCloudSync = false;
        _allPartyInvoices = liveResult.invoices;
        _allPartyReturns = liveResult.returns;
        _allPartyChallans = liveResult.challans;
        _allLedgerEntries = liveResult.statementResult.entries.where((e) => !e.isOpeningBalance).toList();
        _baseOpeningBalance = liveResult.openingBalance;

        _selectedParty = PartySummary(
          partyName: _selectedParty!.partyName,
          partyType: _selectedParty!.partyType,
          groupName: _selectedParty!.groupName,
          phone: _selectedParty!.phone.isNotEmpty ? _selectedParty!.phone : liveResult.partyPhone,
          address: _selectedParty!.address.isNotEmpty ? _selectedParty!.address : liveResult.partyAddress,
          gstin: _selectedParty!.gstin.isNotEmpty ? _selectedParty!.gstin : liveResult.partyGstin,
          totalBills: liveResult.invoices.length,
          totalDebit: liveResult.totalDebit,
          totalCredit: liveResult.totalCredit,
          netBalance: liveResult.closingBalance,
          lastTransactionDate: _selectedParty!.lastTransactionDate,
        );
      } else {
        if (!Platform.isWindows) {
          _isStatementPendingCloudSync = true;
          _allPartyInvoices = [];
          _allPartyReturns = [];
          _allPartyChallans = [];
          _allLedgerEntries = [];
          _baseOpeningBalance = _selectedParty?.netBalance ?? 0.0;
        } else {
          _isStatementPendingCloudSync = false;
          _allPartyInvoices = _ledgerService.getPartyInvoices(pName, logs: logs);
          _allPartyReturns = _ledgerService.getPartyReturns(pName, logs: logs);
          _allPartyChallans = _ledgerService.getPartyChallans(pName, logs: logs);
          final st = _ledgerService.getPartyStatementResult(pName, logs: logs);
          _allLedgerEntries = st.entries.where((e) => !e.isOpeningBalance).toList();
          if (_selectedParty != null && _selectedParty!.netBalance != 0.0 && st.entries.isEmpty) {
            _baseOpeningBalance = _selectedParty!.netBalance;
          } else {
            _baseOpeningBalance = st.openingBalance != 0.0 ? st.openingBalance : (_selectedParty?.netBalance ?? 0.0);
          }
        }
      }
      _applyTabFilters();
    } catch (e, stack) {
      debugPrint('PartyLedgerScreen _refreshDocuments error: $e\n$stack');
      if (!Platform.isWindows && mounted && _selectedParty?.partyName == pName) {
        setState(() {
          _isStatementPendingCloudSync = true;
          _allPartyInvoices = [];
          _allPartyReturns = [];
          _allPartyChallans = [];
          _allLedgerEntries = [];
          _baseOpeningBalance = _selectedParty?.netBalance ?? 0.0;
        });
        _applyTabFilters();
      }
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
      }
    }
  }

  Future<void> _pickCustomDateRangeForTab(int tabIndex) async {
    await _showEasyCustomDateDialog(tabIndex);
  }

  Future<void> _showEasyCustomDateDialog(int tabIndex) async {
    final now = DateTime.now();
    DateTime initFrom;
    DateTime initTo;
    if (tabIndex == 0) {
      initFrom = _invCustomFrom ?? DateTime(2026, 4, 1);
      initTo = _invCustomTo ?? now;
    } else if (tabIndex == 1) {
      initFrom = _retCustomFrom ?? DateTime(2026, 4, 1);
      initTo = _retCustomTo ?? now;
    } else if (tabIndex == 2) {
      initFrom = _chalCustomFrom ?? DateTime(2026, 4, 1);
      initTo = _chalCustomTo ?? now;
    } else {
      initFrom = _ledgerCustomFrom ?? DateTime(2026, 4, 1);
      initTo = _ledgerCustomTo ?? now;
    }

    DateTime selectedFrom = initFrom;
    DateTime selectedTo = initTo;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.date_range_rounded, color: Color(0xFF0F766E), size: 22),
                ),
                const SizedBox(width: 10),
                const Text(
                  'Select Date Range',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ],
            ),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '⚡ Quick 1-Click Presets',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF475569)),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _presetChip('All Time (Multi-Year)', () {
                          setDlgState(() {
                            selectedFrom = DateTime(2020, 4, 1);
                            selectedTo = DateTime(now.year + 1, 3, 31);
                          });
                        }),
                        _presetChip('This FY (2026-27)', () {
                          setDlgState(() {
                            selectedFrom = DateTime(2026, 4, 1);
                            selectedTo = DateTime(2027, 3, 31);
                          });
                        }),
                        _presetChip('Last FY (2025-26)', () {
                          setDlgState(() {
                            selectedFrom = DateTime(2025, 4, 1);
                            selectedTo = DateTime(2026, 3, 31);
                          });
                        }),
                        _presetChip('FY 2024-25', () {
                          setDlgState(() {
                            selectedFrom = DateTime(2024, 4, 1);
                            selectedTo = DateTime(2025, 3, 31);
                          });
                        }),
                        _presetChip('This Month', () {
                          setDlgState(() {
                            selectedFrom = DateTime(now.year, now.month, 1);
                            selectedTo = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
                          });
                        }),
                        _presetChip('Last 30 Days', () {
                          setDlgState(() {
                            selectedFrom = now.subtract(const Duration(days: 30));
                            selectedTo = now;
                          });
                        }),
                        _presetChip('Today', () {
                          setDlgState(() {
                            selectedFrom = DateTime(now.year, now.month, now.day);
                            selectedTo = DateTime(now.year, now.month, now.day, 23, 59, 59);
                          });
                        }),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Divider(height: 1),
                    const SizedBox(height: 14),

                    const Text(
                      '📅 Custom Date Range Selection',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF475569)),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: selectedFrom,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(now.year + 2),
                              );
                              if (picked != null) {
                                setDlgState(() => selectedFrom = picked);
                              }
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                border: Border.all(color: Colors.blueGrey.shade200),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.calendar_today_rounded, size: 16, color: Color(0xFF0F766E)),
                                  const SizedBox(width: 8),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('From Date', style: TextStyle(fontSize: 10, color: Colors.grey)),
                                      Text(_dateFormat.format(selectedFrom), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: selectedTo,
                                firstDate: selectedFrom,
                                lastDate: DateTime(now.year + 2),
                              );
                              if (picked != null) {
                                setDlgState(() => selectedTo = picked);
                              }
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                border: Border.all(color: Colors.blueGrey.shade200),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.event_available_rounded, size: 16, color: Color(0xFF0F766E)),
                                  const SizedBox(width: 8),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('To Date', style: TextStyle(fontSize: 10, color: Colors.grey)),
                                      Text(_dateFormat.format(selectedTo), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: TextButton.icon(
                        onPressed: () async {
                          final picked = await showDateRangePicker(
                            context: ctx,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(now.year + 2),
                            initialDateRange: DateTimeRange(start: selectedFrom, end: selectedTo),
                          );
                          if (picked != null) {
                            setDlgState(() {
                              selectedFrom = picked.start;
                              selectedTo = picked.end;
                            });
                          }
                        },
                        icon: const Icon(Icons.date_range, size: 16, color: Color(0xFF0F766E)),
                        label: const Text('Open Interactive Calendar Picker', style: TextStyle(color: Color(0xFF0F766E), fontSize: 12)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Apply Range'),
              ),
            ],
          );
        },
      ),
    );

    if (result == true) {
      setState(() {
        if (tabIndex == 0) {
          _invCustomFrom = selectedFrom;
          _invCustomTo = selectedTo;
          _invDateFilterKey = 'CUSTOM';
        } else if (tabIndex == 1) {
          _retCustomFrom = selectedFrom;
          _retCustomTo = selectedTo;
          _retDateFilterKey = 'CUSTOM';
        } else if (tabIndex == 2) {
          _chalCustomFrom = selectedFrom;
          _chalCustomTo = selectedTo;
          _chalDateFilterKey = 'CUSTOM';
        } else {
          _ledgerCustomFrom = selectedFrom;
          _ledgerCustomTo = selectedTo;
          _ledgerDateFilterKey = 'CUSTOM';
        }
        _applyTabFilters();
      });
    }
  }

  Future<void> _showCloudLedgerSyncDialog(BuildContext context) async {
    final cancelNotifier = ValueNotifier<bool>(false);
    bool forceAll = false;
    bool autoSyncBusy = BusySqlSyncService().config.isAutoSyncEnabled;
    bool hasTriggeredSync = _ledgerService.isSyncingAllLedgersNotifier.value;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return ValueListenableBuilder<bool>(
              valueListenable: _ledgerService.isSyncingAllLedgersNotifier,
              builder: (ctx, syncing, _) {
                return ValueListenableBuilder<String>(
                  valueListenable: _ledgerService.syncLedgerStatusNotifier,
                  builder: (ctx, status, _) {
                    final isComplete = !syncing && (status.contains('completed') || status.contains('uploaded'));
                    final isError = !syncing && status.contains('error');
                    final isStopped = !syncing && (status.contains('stopped') || (cancelNotifier.value && status.isNotEmpty));
                    final hasFinishedOnce = hasTriggeredSync || isComplete || isError || isStopped;

                    return AlertDialog(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      title: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.cloud_sync_rounded, color: Color(0xFF2563EB), size: 24),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Sync All Ledgers to Cloud', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                                Text('Keeps mobile devices 100% updated with BUSY SQL', style: TextStyle(fontSize: 11, color: Colors.grey)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      content: SizedBox(
                        width: 500,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 1. Dynamic Status Card
                            if (syncing) ...[
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFBFDBFE)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2563EB)),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            status.isNotEmpty ? status : 'Connecting to BUSY SQL Server...',
                                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF1E3A8A)),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    const ClipRRect(
                                      borderRadius: BorderRadius.all(Radius.circular(4)),
                                      child: LinearProgressIndicator(
                                        backgroundColor: Color(0xFFDBEAFE),
                                        color: Color(0xFF2563EB),
                                        minHeight: 6,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    const Text(
                                      'Sync is running in the background. You can close this dialog or keep it open.',
                                      style: TextStyle(fontSize: 11, color: Color(0xFF3B82F6)),
                                    ),
                                  ],
                                ),
                              ),
                            ] else if (isComplete) ...[
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF0FDF4),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFBBF7D0)),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 28),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              const Text(
                                                'Cloud Sync Complete (Done)',
                                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: Color(0xFF166534)),
                                              ),
                                              const SizedBox(width: 8),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFDCFCE7),
                                                  borderRadius: BorderRadius.circular(6),
                                                  border: Border.all(color: const Color(0xFF86EFAC)),
                                                ),
                                                child: const Text('VERIFIED', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF15803D))),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            status,
                                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: Color(0xFF14532D)),
                                          ),
                                          const SizedBox(height: 2),
                                          const Text(
                                            'All party ledgers, invoices, returns, and challans are synced and AES-256 encrypted in Supabase.',
                                            style: TextStyle(fontSize: 11, color: Color(0xFF15803D)),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else if (isError) ...[
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFFECACA)),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 28),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'Cloud Sync Not Completed (Error)',
                                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: Color(0xFF991B1B)),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            status,
                                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: Color(0xFFB91C1C)),
                                          ),
                                          const SizedBox(height: 2),
                                          const Text(
                                            'Please check SQL Server / internet connectivity and click "Re-Scan / Sync Again".',
                                            style: TextStyle(fontSize: 11, color: Color(0xFFB91C1C)),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else if (isStopped) ...[
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFFDE68A)),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.pause_circle_filled_rounded, color: Color(0xFFD97706), size: 28),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'Cloud Sync Stopped by User',
                                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: Color(0xFF92400E)),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            status,
                                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: Color(0xFFB45309)),
                                          ),
                                          const SizedBox(height: 2),
                                          const Text(
                                            'Sync was stopped. You can click "Re-Scan / Sync Again" to resume anytime.',
                                            style: TextStyle(fontSize: 11, color: Color(0xFFB45309)),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.security_rounded, size: 20, color: Color(0xFF0F766E)),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Statements are encrypted using AES-256 before upload. '
                                        'Mobile phones without local SQL access will load full multi-year statements, '
                                        'invoices, returns, and challans instantly.',
                                        style: TextStyle(fontSize: 11.5, color: Colors.blueGrey.shade800, height: 1.35),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            // 2. Auto-sync Option for New BUSY Entries
                            const SizedBox(height: 12),
                            Container(
                              decoration: BoxDecoration(
                                color: autoSyncBusy ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: autoSyncBusy ? const Color(0xFF86EFAC) : const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: SwitchListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                                secondary: Icon(
                                  Icons.sync_outlined,
                                  color: autoSyncBusy ? const Color(0xFF16A34A) : Colors.blueGrey.shade400,
                                  size: 24,
                                ),
                                title: const Text(
                                  'Auto-sync when new entry made in BUSY',
                                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                                ),
                                subtitle: Text(
                                  Platform.isWindows
                                      ? 'Monitors BUSY SQL Server and auto-pushes vouchers and modified party statements to Cloud.'
                                      : 'Auto-sync is controlled by the Windows PC hosting BUSY SQL Server.',
                                  style: TextStyle(fontSize: 11, color: Colors.blueGrey.shade700),
                                ),
                                value: autoSyncBusy,
                                activeThumbColor: const Color(0xFF16A34A),
                                onChanged: Platform.isWindows
                                    ? (val) async {
                                        setDlgState(() => autoSyncBusy = val);
                                        final newCfg = BusySqlSyncService().config.copyWith(isAutoSyncEnabled: val);
                                        await BusySqlSyncService().saveConfig(newCfg);
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(
                                              content: Text(val
                                                  ? 'Auto-sync enabled: New BUSY entries will automatically upload to Cloud.'
                                                  : 'Auto-sync disabled.'),
                                              duration: const Duration(seconds: 3),
                                              backgroundColor: val ? const Color(0xFF059669) : Colors.blueGrey,
                                            ),
                                          );
                                        }
                                      }
                                    : null,
                              ),
                            ),

                            // 3. Force Full Re-sync Checkbox
                            if (!syncing) ...[
                              const SizedBox(height: 6),
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: const Text('Force full re-sync for all parties', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                subtitle: const Text('Unchecked: syncs pending parties or those older than 24h (faster)', style: TextStyle(fontSize: 11)),
                                value: forceAll,
                                onChanged: (v) => setDlgState(() => forceAll = v ?? false),
                              ),
                            ],
                          ],
                        ),
                      ),
                      actions: [
                        if (syncing) ...[
                          TextButton(
                            onPressed: () {
                              cancelNotifier.value = true;
                              setDlgState(() {});
                            },
                            child: const Text('Stop Sync', style: TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
                          ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('Run in Background'),
                          ),
                        ] else ...[
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: Text(
                              hasFinishedOnce ? 'Close' : 'Cancel',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            ),
                            onPressed: () {
                              cancelNotifier.value = false;
                              hasTriggeredSync = true;
                              setDlgState(() {});
                              _ledgerService.syncAllPartyLedgersToCloud(
                                forceAll: forceAll,
                                cancelNotifier: cancelNotifier,
                              );
                            },
                            icon: Icon(
                              hasFinishedOnce ? Icons.refresh_rounded : Icons.cloud_upload_outlined,
                              size: 16,
                            ),
                            label: Text(hasFinishedOnce ? 'Re-Scan / Sync Again' : 'Start Sync'),
                          ),
                        ],
                      ],
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _presetChip(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF2F2F7),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFE5E5EA), width: 0.8),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1D1D1F),
            letterSpacing: -0.2,
          ),
        ),
      ),
    );
  }

  Widget _buildDateFilterDropdown({
    required String selectedKey,
    required ValueChanged<String> onChanged,
    required VoidCallback onPickCustom,
  }) {
    final validKeys = [
      ..._availableFYears.map((fy) => 'FY_${fy.shortName}'),
      'THIS_MONTH',
      'LAST_30_DAYS',
      'ALL_TIME',
      'CUSTOM',
    ];
    final safeValue = validKeys.contains(selectedKey) ? selectedKey : validKeys.firstOrNull;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1-Click Quick Presets for fast switching
        _quickDateChip(
          label: 'All Time',
          isSelected: selectedKey == 'ALL_TIME',
          onTap: () {
            onChanged('ALL_TIME');
          },
        ),
        const SizedBox(width: 4),
        if (_availableFYears.isNotEmpty) ...[
          _quickDateChip(
            label: _availableFYears[0].shortName,
            isSelected: selectedKey == 'FY_${_availableFYears[0].shortName}',
            onTap: () {
              onChanged('FY_${_availableFYears[0].shortName}');
            },
          ),
          const SizedBox(width: 4),
        ],
        if (_availableFYears.length > 1) ...[
          _quickDateChip(
            label: _availableFYears[1].shortName,
            isSelected: selectedKey == 'FY_${_availableFYears[1].shortName}',
            onTap: () {
              onChanged('FY_${_availableFYears[1].shortName}');
            },
          ),
          const SizedBox(width: 4),
        ],
        _quickDateChip(
          label: selectedKey == 'CUSTOM' ? 'Custom 📅' : 'Custom...',
          isSelected: selectedKey == 'CUSTOM',
          onTap: onPickCustom,
        ),
        const SizedBox(width: 6),

        // Dropdown Menu for all specific financial years / periods
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFFF2F2F7),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE5E5EA), width: 0.8),
          ),
          child: DropdownButton<String>(
            value: safeValue,
            underline: const SizedBox(),
            isDense: true,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5, color: Color(0xFF1D1D1F)),
            items: [
              ..._availableFYears.map((fy) {
                return DropdownMenuItem(
                  value: 'FY_${fy.shortName}',
                  child: Text(fy.label),
                );
              }),
              const DropdownMenuItem(value: 'THIS_MONTH', child: Text('This Month')),
              const DropdownMenuItem(value: 'LAST_30_DAYS', child: Text('Last 30 Days')),
              const DropdownMenuItem(value: 'ALL_TIME', child: Text('All Time History')),
              const DropdownMenuItem(value: 'CUSTOM', child: Text('Custom Range...')),
            ],
            onChanged: (val) {
              if (val == null) return;
              if (val == 'CUSTOM') {
                onPickCustom();
              } else {
                onChanged(val);
              }
            },
          ),
        ),
      ],
    );
  }

  Widget _quickDateChip({required String label, required bool isSelected, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeInOut,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? AppThemeService().tabSelectedColor : AppThemeService().inputFillColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppThemeService().tabSelectedColor : AppThemeService().borderColor,
            width: 0.8,
          ),
          boxShadow: isSelected
            ? [
                BoxShadow(
                  color: AppThemeService().tabSelectedColor.withValues(alpha: 0.25),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected ? AppThemeService().tabSelectedTextColor : AppThemeService().primaryTextColor,
            letterSpacing: -0.2,
          ),
        ),
      ),
    );
  }

  void _openCatalogItemPicker() {
    final Map<String, int> partyItemCounts = {};
    for (final b in [..._allPartyInvoices, ..._allPartyReturns, ..._allPartyChallans]) {
      for (final bi in b.items) {
        final k = bi.itemName.toLowerCase().trim();
        partyItemCounts[k] = (partyItemCounts[k] ?? 0) + 1;
      }
    }

    showDialog(
      context: context,
      builder: (ctx) {
        String filterQuery = '';
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final allItems = _supabaseService.allItems;
            final q = filterQuery.trim().toLowerCase();
            final filtered = q.isEmpty
                ? allItems
                : allItems.where((it) {
                    return it.name.toLowerCase().contains(q) ||
                        it.alias.toLowerCase().contains(q) ||
                        it.hsnCode.toLowerCase().contains(q);
                  }).toList();

            final screenWidth = MediaQuery.of(ctx).size.width;
            final screenHeight = MediaQuery.of(ctx).size.height;

            return Dialog(
              insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: Container(
                width: screenWidth > 720 ? 680 : screenWidth * 0.95,
                height: screenHeight > 620 ? 560 : screenHeight * 0.88,
                padding: EdgeInsets.all(screenWidth < 600 ? 12 : 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.inventory_2_outlined, color: Color(0xFF0F766E), size: 22),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Search Catalog Item',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                              ),
                              Text(
                                'Select an item to see if it was in challans, invoices, or returns for this party',
                                style: TextStyle(fontSize: 11, color: Colors.grey),
                              ),
                            ],
                          ),
                        ),
                        if (_selectedCatalogItemName != null)
                          TextButton.icon(
                            onPressed: () {
                              setState(() {
                                _selectedCatalogItemName = null;
                                _applyTabFilters();
                              });
                              Navigator.pop(ctx);
                            },
                            icon: const Icon(Icons.clear_all, size: 16, color: Colors.red),
                            label: const Text('Clear Filter', style: TextStyle(color: Colors.red, fontSize: 12)),
                          ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: 'Type item name, SKU, alias, or HSN...',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setModalState(() => filterQuery = val);
                      },
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Showing ${filtered.length} of ${allItems.length} items in software catalog',
                      style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: filtered.isEmpty
                          ? Center(
                              child: Text(
                                'No matching items found for "$filterQuery"',
                                style: const TextStyle(color: Colors.grey),
                              ),
                            )
                          : ListView.separated(
                              itemCount: filtered.length,
                              separatorBuilder: (_, _) => const Divider(height: 1),
                              itemBuilder: (ctx, i) {
                                final it = filtered[i];
                                final isSelected = _selectedCatalogItemName == it.name;

                                // Check how many documents for current party contain this item
                                final countInParty = partyItemCounts[it.name.toLowerCase().trim()] ?? 0;

                                return ListTile(
                                  dense: true,
                                  selected: isSelected,
                                  selectedTileColor: const Color(0xFF0F766E).withValues(alpha: 0.08),
                                  title: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          it.name,
                                          style: TextStyle(
                                            fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                                            color: isSelected ? const Color(0xFF0F766E) : Colors.black87,
                                          ),
                                        ),
                                      ),
                                      if (countInParty > 0)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.teal.shade50,
                                            borderRadius: BorderRadius.circular(4),
                                            border: Border.all(color: Colors.teal.shade200),
                                          ),
                                          child: Text(
                                            '$countInParty party doc(s)',
                                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.teal.shade800),
                                          ),
                                        ),
                                    ],
                                  ),
                                  subtitle: Text(
                                    'Stock: ${it.stock % 1 == 0 ? it.stock.toInt() : it.stock} ${it.unit}'
                                    '${it.hsnCode.isNotEmpty ? " • HSN: ${it.hsnCode}" : ""}'
                                    '${it.group.isNotEmpty ? " • Group: ${it.group}" : ""}',
                                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                  ),
                                  onTap: () {
                                    setState(() {
                                      _selectedCatalogItemName = it.name;
                                      _applyTabFilters();
                                    });
                                    Navigator.pop(ctx);
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildItemFilterChip() {
    if (_selectedCatalogItemName == null) {
      return OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          visualDensity: VisualDensity.compact,
          side: BorderSide(color: Colors.grey.shade300),
        ),
        onPressed: _openCatalogItemPicker,
        icon: const Icon(Icons.inventory_2_outlined, size: 14, color: Color(0xFF0F766E)),
        label: const Text('Filter by Item', style: TextStyle(fontSize: 11.5, color: Color(0xFF0F766E))),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFF0F766E).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.inventory_2_rounded, size: 14, color: Color(0xFF0F766E)),
          const SizedBox(width: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(
              _selectedCatalogItemName!,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF0F766E)),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: () => setState(() {
              _selectedCatalogItemName = null;
              _applyTabFilters();
            }),
            child: const Icon(Icons.close_rounded, size: 15, color: Color(0xFF0F766E)),
          ),
        ],
      ),
    );
  }

  void _openBillModal(PartyBill bill) {
    showDialog(
      context: context,
      builder: (ctx) => _BillDetailsModal(
        bill: bill,
        selectedItemName: _selectedCatalogItemName,
        onViewPdf: () {
          Navigator.pop(ctx);
          _viewPdfModal(
            title: '${bill.classification.busyTypeCode}_${bill.voucherNo}',
            pdfBytesBuilder: () => PartyBillPdfService.generateBillPdf(bill),
          );
        },
      ).animate().scale(begin: Offset(0.8, 0.8), curve: Curves.elasticOut, duration: 600.ms),
    );
  }

  /// Opens an interactive in-app PDF preview modal WITHOUT forcing the printer dialog
  void _viewPdfModal({
    required String title,
    required Future<Uint8List> Function() pdfBytesBuilder,
  }) {
    showDialog(
      context: context,
      builder: (ctx) {
        final screenWidth = MediaQuery.of(ctx).size.width;
        final screenHeight = MediaQuery.of(ctx).size.height;

        return Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Container(
            width: screenWidth > 950 ? 900 : screenWidth * 0.95,
            height: screenHeight > 750 ? 720 : screenHeight * 0.92,
            padding: EdgeInsets.all(screenWidth < 600 ? 10 : 16),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.picture_as_pdf_outlined, color: Color(0xFF0F766E), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title.replaceAll('_', ' '),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        const Text(
                          'In-App Document Viewer • Zoom, Inspect & Save',
                          style: TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close Viewer',
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const Divider(height: 16),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: PdfPreview(
                    build: (format) async => await pdfBytesBuilder(),
                    canChangeOrientation: false,
                    canChangePageFormat: false,
                    canDebug: false,
                    allowPrinting: true,
                    allowSharing: true,
                    pdfFileName: '$title.pdf',
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

  void _viewStatementPdf() {
    if (_selectedParty == null || _statementResult == null) return;
    final (from, to, periodLabel) = _resolveActiveDateRange();

    _viewPdfModal(
      title: 'Statement_${_selectedParty!.partyName}',
      pdfBytesBuilder: () => PartyBillPdfService.generateStatementPdf(
        partyName: _selectedParty!.partyName,
        entries: _statementResult!.entries,
        totalDebit: _statementResult!.totalDebit,
        totalCredit: _statementResult!.totalCredit,
        netBalance: _statementResult!.closingBalance,
        openingBalance: _statementResult!.openingBalance,
        periodLabel: periodLabel,
        fromDate: from,
        toDate: to,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 950;

    return Scaffold(
      backgroundColor: AppThemeService().pageBackgroundColor,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : isDesktop
              ? Row(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeInOut,
                      width: _partySidebarCollapsed ? 0 : 270,
                      child: ClipRect(
                        child: OverflowBox(
                          minWidth: 270,
                          maxWidth: 270,
                          alignment: Alignment.topLeft,
                          child: _buildPartySidebar(),
                        ),
                      ),
                    ),
                    if (!_partySidebarCollapsed)
                      VerticalDivider(width: 1, thickness: 1, color: AppThemeService().borderColor),
                    Expanded(
                      child: _buildMainContentArea(),
                    ),
                  ],
                )
              : Column(
                  children: [
                    _buildMobilePartyHeader(),
                    Expanded(
                      child: _buildMainContentArea(),
                    ),
                  ],
                ),
    );
  }

  // ---------------------------------------------------------------------------
  // LEFT SIDEBAR: PARTY DIRECTORY & SEARCH
  // ---------------------------------------------------------------------------
  Widget _buildPartySidebar() {
    return Container(
      color: AppThemeService().sidebarBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Sidebar Header
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppThemeService().tabSelectedSoftColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(Icons.account_balance_outlined, color: AppThemeService().tabIndicatorColor, size: 18),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Party Accounts',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppThemeService().primaryTextColor),
                      ),
                      Text(
                        'Directory',
                        style: TextStyle(fontSize: 10, color: AppThemeService().secondaryTextColor),
                      ),
                    ],
                  ),
                ),
                if (Platform.isWindows)
                  Tooltip(
                    message: 'Sync All Ledgers to Cloud (for Mobile Phone)',
                    child: IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.cloud_upload_outlined, color: Color(0xFF2563EB), size: 19),
                      onPressed: () => _showCloudLedgerSyncDialog(context),
                    ),
                  ),
                Tooltip(
                  message: 'Hide Parties (Maximize Ledger)',
                  child: IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.first_page_rounded, color: AppThemeService().secondaryTextColor, size: 20),
                    onPressed: () => setState(() => _partySidebarCollapsed = true),
                  ),
                ),
              ],
            ),
          ),

          // Search Box
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: TextField(
              controller: _searchPartyCtrl,
              decoration: InputDecoration(
                hintText: 'Search account...',
                prefixIcon: const Icon(Icons.search, size: 16),
                suffixIcon: _searchPartyCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 14),
                        onPressed: () {
                          _searchPartyCtrl.clear();
                          _filterPartiesList();
                        },
                      )
                    : null,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                isDense: true,
              ),
              onChanged: (_) => _onPartySearchChanged(),
            ),
          ),

          // Filter Category Chips: All / Buyers / Suppliers / Bank & Cash / Expenses / Transport / Salary / Sarafi / Other
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                _buildDirectoryFilterChip('All', 'All', Icons.people_alt_outlined),
                _buildDirectoryFilterChip('Buyers', 'Customer', Icons.storefront_outlined),
                _buildDirectoryFilterChip('Suppliers', 'Supplier', Icons.inventory_2_outlined),
                _buildDirectoryFilterChip('Bank', 'Bank', Icons.account_balance_rounded),
                _buildDirectoryFilterChip('Expense', 'Expense', Icons.receipt_outlined),
                _buildDirectoryFilterChip('Transport', 'Transport', Icons.local_shipping_outlined),
                _buildDirectoryFilterChip('Salary', 'Salary', Icons.badge_outlined),
                _buildDirectoryFilterChip('Sarafi', 'Sarafi', Icons.currency_rupee_rounded),
                _buildDirectoryFilterChip('Other', 'Other', Icons.category_outlined),
              ],
            ),
          ),
          const SizedBox(height: 4),

          // Party List View
          Expanded(
            child: _parties.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'No parties found with account activity.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                      ),
                    ),
                  )
                : ListView.separated(
                    addAutomaticKeepAlives: false,
                    itemCount: _parties.length,
                    separatorBuilder: (ctx, i) => const Divider(height: 1),
                    itemBuilder: (ctx, i) {
                      final party = _parties[i];
                      final isSelected = _selectedParty?.partyName == party.partyName;

                      return _HoverablePartyItem(
                        party: party,
                        isSelected: isSelected,
                        onTap: () => _onSelectParty(party),
                        currency: _currency,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDirectoryFilterChip(String label, String value, IconData icon) {
    final isSelected = _partyFilterType == value;
    return InkWell(
      onTap: () {
        setState(() => _partyFilterType = value);
        _filterPartiesList();
      },
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? AppThemeService().tabSelectedColor : AppThemeService().inputFillColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? AppThemeService().tabSelectedColor : AppThemeService().borderColor,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 12,
              color: isSelected ? AppThemeService().tabSelectedTextColor : AppThemeService().secondaryTextColor,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? AppThemeService().tabSelectedTextColor : AppThemeService().primaryTextColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobilePartyHeader() {
    final party = _selectedParty;
    final isBank = party?.partyType == 'Bank';
    final bal = _statementResult?.closingBalance ?? party?.netBalance ?? 0.0;
    final (_, _, periodLabel) = _resolveActiveDateRange();

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      decoration: BoxDecoration(
        color: AppThemeService().headerBackgroundColor,
        border: Border(bottom: BorderSide(color: AppThemeService().borderColor, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Row 1: Party info + Balance + Search / Change + Overflow Menu
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: AppThemeService().tabSelectedSoftColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  isBank ? Icons.account_balance_rounded : Icons.business_rounded,
                  color: AppThemeService().tabIndicatorColor,
                  size: 18,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            party?.partyName ?? 'Select Party Account',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              letterSpacing: -0.2,
                              color: AppThemeService().primaryTextColor,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (party != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: AppThemeService().tabSelectedSoftColor,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              party.partyType.toUpperCase(),
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                color: AppThemeService().tabIndicatorColor,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (party != null)
                      Text(
                        'Bal: Rs. ${_currency.format(bal.abs())} ${bal >= 0 ? "Dr" : "Cr"} • $periodLabel',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: bal >= 0 ? const Color(0xFF16A34A) : const Color(0xFFD97706),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              // Search / Change Party button
              InkWell(
                onTap: _openMobilePartyDirectorySheet,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.2)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.search_rounded, size: 15, color: Color(0xFF0F766E)),
                      SizedBox(width: 4),
                      Text(
                        'Change',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 20, color: Color(0xFF64748B)),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onSelected: (val) {
                  if (val == 'refresh') {
                    _ledgerService.clearLiveCache();
                    _refreshDocumentsForCurrentParty(forceRefresh: true);
                  } else if (val == 'pdf') {
                    _viewStatementPdf();
                  }
                },
                itemBuilder: (ctx) => [
                  const PopupMenuItem(
                    value: 'refresh',
                    child: Row(
                      children: [
                        Icon(Icons.refresh_rounded, size: 16, color: Color(0xFF0F766E)),
                        SizedBox(width: 8),
                        Text('Refresh BUSY Data'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'pdf',
                    enabled: _statementResult?.entries.isNotEmpty ?? false,
                    child: const Row(
                      children: [
                        Icon(Icons.picture_as_pdf_rounded, size: 16, color: Color(0xFFDC2626)),
                        SizedBox(width: 8),
                        Text('Export Statement PDF'),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),

          // Row 2: Clean 4-segment tab bar
          Row(
            children: [
              Expanded(child: _buildMobileSegmentTab(3, 'Ledger', _allLedgerEntries.length)),
              const SizedBox(width: 4),
              Expanded(child: _buildMobileSegmentTab(0, 'Invoices', _partyInvoices.length)),
              const SizedBox(width: 4),
              Expanded(child: _buildMobileSegmentTab(2, 'Challans', _partyChallans.length)),
              const SizedBox(width: 4),
              Expanded(child: _buildMobileSegmentTab(1, 'Returns', _partyReturns.length)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMobileSegmentTab(int index, String label, int count) {
    final isSelected = _selectedMainTab == index;
    return InkWell(
      onTap: () {
        setState(() {
          _selectedMainTab = index;
          _searchVoucherCtrl.clear();
        });
      },
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppThemeService().tabSelectedColor : AppThemeService().inputFillColor,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Center(
          child: Text(
            count > 0 ? '$label ($count)' : label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
              color: isSelected ? AppThemeService().tabSelectedTextColor : AppThemeService().secondaryTextColor,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  void _openMobilePartyDirectorySheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppThemeService().cardBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetCtx) {
        String query = '';
        String filterType = _partyFilterType;

        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final q = query.trim().toLowerCase();
            final filtered = _allParties.where((p) {
              if (filterType != 'All') {
                if (filterType == 'Customer' && p.partyType != 'Customer') return false;
                if (filterType == 'Supplier' && p.partyType != 'Supplier') return false;
                if (filterType == 'Bank' && p.partyType != 'Bank') return false;
                if (filterType == 'Transport' && p.partyType != 'Transport') return false;
                if (filterType == 'Expense' &&
                    p.partyType != 'Expense' &&
                    p.partyType != 'Salary' &&
                    p.partyType != 'Sarafi') {
                  return false;
                }
                if (filterType == 'Salary' && p.partyType != 'Salary') return false;
                if (filterType == 'Sarafi' && p.partyType != 'Sarafi') return false;
                if (filterType == 'Other' &&
                    (p.partyType == 'Customer' ||
                        p.partyType == 'Supplier' ||
                        p.partyType == 'Bank' ||
                        p.partyType == 'Transport' ||
                        p.partyType == 'Expense' ||
                        p.partyType == 'Salary' ||
                        p.partyType == 'Sarafi')) {
                  return false;
                }
              }
              if (q.isEmpty) return true;
              return p.partyName.toLowerCase().contains(q) ||
                  p.partyType.toLowerCase().contains(q) ||
                  p.groupName.toLowerCase().contains(q) ||
                  p.phone.contains(q) ||
                  p.gstin.toLowerCase().contains(q);
            }).toList();

            return DraggableScrollableSheet(
              initialChildSize: 0.85,
              minChildSize: 0.5,
              maxChildSize: 0.95,
              expand: false,
              builder: (ctx, scrollCtrl) {
                return Column(
                  children: [
                    // Handle bar
                    Container(
                      margin: const EdgeInsets.only(top: 10, bottom: 6),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    // Header
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.account_balance_outlined, color: Color(0xFF0F766E), size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Select Party / Account',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppThemeService().primaryTextColor),
                                ),
                                Text(
                                  'Search across all customers, suppliers, expenses & transport',
                                  style: TextStyle(fontSize: 11, color: AppThemeService().secondaryTextColor),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(sheetCtx),
                          ),
                        ],
                      ),
                    ),
                    // Search box
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      child: TextField(
                        autofocus: false,
                        decoration: InputDecoration(
                          hintText: 'Search by party name, phone, or group...',
                          prefixIcon: const Icon(Icons.search, size: 18),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          isDense: true,
                        ),
                        onChanged: (val) => setSheetState(() => query = val),
                      ),
                    ),
                    // Category filter chips
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      child: Wrap(
                        spacing: 5,
                        runSpacing: 5,
                        children: [
                          _buildSheetFilterChip('All', 'All', Icons.people_alt_outlined, filterType, (t) => setSheetState(() => filterType = t)),
                          _buildSheetFilterChip('Buyers', 'Customer', Icons.storefront_outlined, filterType, (t) => setSheetState(() => filterType = t)),
                          _buildSheetFilterChip('Suppliers', 'Supplier', Icons.inventory_2_outlined, filterType, (t) => setSheetState(() => filterType = t)),
                          _buildSheetFilterChip('Bank & Cash', 'Bank', Icons.account_balance_rounded, filterType, (t) => setSheetState(() => filterType = t)),
                          _buildSheetFilterChip('Expenses', 'Expense', Icons.receipt_outlined, filterType, (t) => setSheetState(() => filterType = t)),
                          _buildSheetFilterChip('Transport', 'Transport', Icons.local_shipping_outlined, filterType, (t) => setSheetState(() => filterType = t)),
                          _buildSheetFilterChip('Salary', 'Salary', Icons.badge_outlined, filterType, (t) => setSheetState(() => filterType = t)),
                          _buildSheetFilterChip('Sarafi', 'Sarafi', Icons.currency_rupee_rounded, filterType, (t) => setSheetState(() => filterType = t)),
                          _buildSheetFilterChip('Other', 'Other', Icons.category_outlined, filterType, (t) => setSheetState(() => filterType = t)),
                        ],
                      ),
                    ),
                    const Divider(height: 8),
                    // List of parties
                    Expanded(
                      child: filtered.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: Text(
                                  query.isEmpty
                                      ? 'No parties in this category.'
                                      : 'No parties found matching "$query".',
                                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                                ),
                              ),
                            )
                          : ListView.separated(
                              controller: scrollCtrl,
                              itemCount: filtered.length,
                              separatorBuilder: (c, i) => const Divider(height: 1),
                              itemBuilder: (c, i) {
                                final p = filtered[i];
                                final isSelected = _selectedParty?.partyName == p.partyName;
                                return ListTile(
                                  dense: true,
                                  selected: isSelected,
                                  selectedTileColor: const Color(0xFF0F766E).withValues(alpha: 0.08),
                                  leading: CircleAvatar(
                                    radius: 16,
                                    backgroundColor: isSelected ? const Color(0xFF0F766E) : Colors.blueGrey.shade100,
                                    child: Text(
                                      p.partyName.isNotEmpty ? p.partyName[0].toUpperCase() : 'P',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: isSelected ? Colors.white : Colors.blueGrey.shade800,
                                      ),
                                    ),
                                  ),
                                  title: Text(
                                    p.partyName,
                                    style: TextStyle(
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                                      fontSize: 13,
                                      color: isSelected ? const Color(0xFF0F766E) : const Color(0xFF0F172A),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${p.partyType} • ${p.totalBills} bills • Net Bal: Rs. ${_currency.format(p.netBalance.abs())} ${p.netBalance >= 0 ? "Dr" : "Cr"}',
                                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: isSelected
                                      ? const Icon(Icons.check_circle, color: Color(0xFF0F766E), size: 18)
                                      : null,
                                  onTap: () {
                                    Navigator.pop(sheetCtx);
                                    setState(() => _partyFilterType = filterType);
                                    _onSelectParty(p);
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildSheetFilterChip(String label, String value, IconData icon, String currentVal, ValueChanged<String> onSelect) {
    final isSelected = currentVal == value;
    return InkWell(
      onTap: () => onSelect(value),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF0F766E) : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? const Color(0xFF0F766E) : Colors.blueGrey.shade200,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: isSelected ? Colors.white : Colors.blueGrey.shade700),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? Colors.white : Colors.blueGrey.shade800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // MAIN CONTENT AREA: 4 DEDICATED TABS
  // 0: Invoices (Bills) | 1: Sale Returns | 2: Delivery Challans | 3: Account Ledger
  // ---------------------------------------------------------------------------
  Widget _buildMainContentArea() {
    if (_selectedParty == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.person_search_outlined, size: 56, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            const Text(
              'Select a party from the left directory to view their workspace',
              style: TextStyle(fontSize: 14, color: Colors.grey),
            ),
            if (_partySidebarCollapsed) ...[
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                onPressed: () => setState(() => _partySidebarCollapsed = false),
                icon: const Icon(Icons.view_sidebar_rounded, size: 18),
                label: const Text('Open Party Directory'),
              ),
            ],
          ],
        ),
      );
    }

    final party = _selectedParty!;
    final (_, _, periodLabel) = _resolveActiveDateRange();
    final isDesktop = MediaQuery.of(context).size.width >= 950;

    if (!isDesktop) {
      return _buildSelectedTabBody();
    }

    return Column(
      children: [
        // 1. Party Header Banner (Responsive)
        _buildPartyWorkspaceHeader(party, periodLabel),

        // 2. The 4 Main WorkSpace Tabs:
        // [Invoices (Bills)] | [Sale Returns] | [Delivery Challans] | [Account Ledger]
        Container(
          color: AppThemeService().headerBackgroundColor,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildMainTab(0, 'Invoices / Bills (${_partyInvoices.length})', Icons.receipt_long_rounded),
                const SizedBox(width: 8),
                _buildMainTab(1, 'Sale Returns (${_partyReturns.length})', Icons.replay_rounded),
                const SizedBox(width: 8),
                _buildMainTab(2, 'Delivery Challans (${_partyChallans.length})', Icons.local_shipping_outlined),
                const SizedBox(width: 8),
                _buildMainTab(3, 'Account Ledger (BUSY)', Icons.account_balance_rounded),
              ],
            ),
          ),
        ),
        Divider(height: 1, color: AppThemeService().borderColor),

        // 3. Tab Body
        Expanded(
          child: _buildSelectedTabBody(),
        ),
      ],
    );
  }

  Widget _buildPartyWorkspaceHeader(PartySummary party, String periodLabel) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 650;

        if (isNarrow) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: AppThemeService().headerBackgroundColor,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Line 1: Icon + Party Name (with TextOverflow.ellipsis) + Party Type badge
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(Icons.business_rounded, color: Color(0xFF0F766E), size: 18),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        party.partyName,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        party.partyType.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),

                // Line 2: Period Label Badge + Activity counts + Net Balance
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: Colors.blueGrey.shade50,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.blueGrey.shade200),
                      ),
                      child: Text(
                        periodLabel,
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: Colors.blueGrey.shade800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final effBal = _statementResult?.closingBalance ?? party.netBalance;
                          return Text(
                            '${_partyInvoices.length} Inv • ${_partyReturns.length} Ret • ${_partyChallans.length} Chal • Bal: Rs. ${_currency.format(effBal.abs())} ${effBal >= 0 ? "Dr" : "Cr"}',
                            style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          );
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Line 3: Two action buttons nicely arranged in a Row with Expanded
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0F766E),
                          side: const BorderSide(color: Color(0xFF0F766E)),
                          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: _isRefreshing
                            ? null
                            : () {
                                _ledgerService.clearLiveCache();
                                _refreshDocumentsForCurrentParty(forceRefresh: true);
                              },
                        icon: _isRefreshing
                            ? const SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync_rounded, size: 15),
                        label: Text(
                          _isRefreshing ? 'Syncing...' : 'Sync BUSY Live',
                          style: const TextStyle(fontSize: 11),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F766E),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: _statementResult?.entries.isEmpty ?? true ? null : _viewStatementPdf,
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                        label: const Text(
                          'Export Statement PDF',
                          style: TextStyle(fontSize: 11),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }

        // Desktop layout (constraints.maxWidth >= 650)
        return Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
          color: AppThemeService().headerBackgroundColor,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppThemeService().tabSelectedSoftColor,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(Icons.business_rounded, color: AppThemeService().tabIndicatorColor, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            party.partyName,
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppThemeService().primaryTextColor),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            party.partyType.toUpperCase(),
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0F766E),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: Colors.blueGrey.shade50,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.blueGrey.shade200),
                          ),
                          child: Text(
                            periodLabel,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.blueGrey.shade800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 1),
                    Builder(
                      builder: (context) {
                        final effBal = _statementResult?.closingBalance ?? party.netBalance;
                        return Text(
                          '${_partyInvoices.length} Inv • ${_partyReturns.length} Ret • ${_partyChallans.length} Chal • Net Balance: Rs. ${_currency.format(effBal.abs())} ${effBal >= 0 ? "Dr" : "Cr"}',
                          style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600),
                          overflow: TextOverflow.ellipsis,
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0F766E),
                      side: const BorderSide(color: Color(0xFF0F766E)),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _isRefreshing
                        ? null
                        : () {
                            _ledgerService.clearLiveCache();
                            _refreshDocumentsForCurrentParty(forceRefresh: true);
                          },
                    icon: _isRefreshing
                        ? const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded, size: 15),
                    label: Text(_isRefreshing ? 'Syncing...' : 'Sync BUSY Live', style: const TextStyle(fontSize: 11)),
                  ),
                  if (Platform.isWindows) ...[
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF2563EB),
                        side: const BorderSide(color: Color(0xFF2563EB)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _showCloudLedgerSyncDialog(context),
                      icon: const Icon(Icons.cloud_upload_outlined, size: 15),
                      label: const Text('Cloud Sync All', style: TextStyle(fontSize: 11)),
                    ),
                  ],
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _statementResult?.entries.isEmpty ?? true ? null : _viewStatementPdf,
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                    label: const Text('Statement PDF', style: TextStyle(fontSize: 11)),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _partySidebarCollapsed ? const Color(0xFF0F766E) : Colors.blueGrey.shade700,
                      side: BorderSide(
                        color: _partySidebarCollapsed ? const Color(0xFF0F766E) : Colors.blueGrey.shade300,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => setState(() => _partySidebarCollapsed = !_partySidebarCollapsed),
                    icon: Icon(
                      _partySidebarCollapsed ? Icons.view_sidebar_rounded : Icons.fullscreen_rounded,
                      size: 15,
                    ),
                    label: Text(_partySidebarCollapsed ? 'Show Directory' : 'Maximize Ledger', style: const TextStyle(fontSize: 11)),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMainTab(int index, String title, IconData icon) {
    final isSelected = _selectedMainTab == index;
    return InkWell(
      onTap: () {
        setState(() {
          _selectedMainTab = index;
          _searchVoucherCtrl.clear();
        });
      },
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? AppThemeService().tabSelectedSoftColor
              : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? AppThemeService().tabIndicatorColor.withValues(alpha: 0.35)
                : Colors.transparent,
            width: 1.2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: isSelected ? AppThemeService().tabIndicatorColor : Colors.grey.shade600,
            ),
            const SizedBox(width: 8),
            Text(
              title,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                color: isSelected ? AppThemeService().tabIndicatorColor : const Color(0xFF475569),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectedTabBody() {
    switch (_selectedMainTab) {
      case 0:
        return _buildInvoicesTab();
      case 1:
        return _buildReturnsTab();
      case 2:
        return _buildChallansTab();
      case 3:
      default:
        return _buildLedgerTab();
    }
  }

  // ---------------------------------------------------------------------------
  // TAB 0: INVOICES (BILLS) WORKSPACE
  // Independent Date Filter + 7 Series + Catalog Item Search + Dual Search
  // ---------------------------------------------------------------------------
  Widget _buildInvoicesTab() {
    final q = _searchVoucherCtrl.text.trim().toLowerCase();

    // 1. Filter by Series
    final seriesFiltered = _partyInvoices.where((bill) {
      if (_invoiceSeriesFilter == 'All') return true;
      return bill.seriesName.toLowerCase() == _invoiceSeriesFilter.toLowerCase();
    }).toList();

    // 2. Filter by Catalog Item (if selected)
    final itemFiltered = seriesFiltered.where((bill) {
      if (_selectedCatalogItemName == null) return true;
      final target = _selectedCatalogItemName!.toLowerCase();
      return bill.items.any((i) =>
          i.itemName.toLowerCase().contains(target) ||
          i.description.toLowerCase().contains(target));
    }).toList();

    // 3. Search: Invoice #, Series, Item Name, Item Desc, Ref Challan, E-Way, IRN, Transport
    final searched = itemFiltered.where((bill) {
      if (q.isEmpty) return true;
      final matchVch = bill.voucherNo.toLowerCase().contains(q);
      final matchSeries = bill.seriesName.toLowerCase().contains(q);
      final matchItem = bill.items.any((i) =>
          i.itemName.toLowerCase().contains(q) ||
          i.description.toLowerCase().contains(q));
      final matchChallan = bill.refChallanNos.toLowerCase().contains(q);
      final matchEwb = bill.eWayBillNo.toLowerCase().contains(q);
      final matchIrn = bill.eInvIrn.toLowerCase().contains(q);
      final matchTransport = bill.transport.toLowerCase().contains(q) ||
          bill.vehicleNo.toLowerCase().contains(q) ||
          bill.station.toLowerCase().contains(q) ||
          bill.grNo.toLowerCase().contains(q);
      return matchVch ||
          matchSeries ||
          matchItem ||
          matchChallan ||
          matchEwb ||
          matchIrn ||
          matchTransport;
    }).toList();

    final displayList = _sortNewestFirst ? searched : searched.reversed.toList();
    final totalInvoiced = searched.fold(0.0, (sum, b) => sum + b.totalAmount);

    return Column(
      children: [
        // Invoices Toolbar: Date Dropdown, Search, Item Filter & Series Chips
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          color: AppThemeService().headerBackgroundColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    // Dedicated Independent Date Filter Dropdown
                    _buildDateFilterDropdown(
                      selectedKey: _invDateFilterKey,
                      onChanged: (val) {
                        setState(() {
                          _invDateFilterKey = val;
                          _applyTabFilters();
                        });
                      },
                      onPickCustom: () => _pickCustomDateRangeForTab(0),
                    ),
                    const SizedBox(width: 10),

                    // Search Box
                    SizedBox(
                      width: ResponsiveLayout.value(
                        context,
                        mobile: 140,
                        tablet: 180,
                        desktop: 220,
                      ),
                      child: TextField(
                        controller: _searchVoucherCtrl,
                        decoration: InputDecoration(
                          hintText: 'Search bill # or item...',
                          prefixIcon: const Icon(Icons.search, size: 16),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          isDense: true,
                        ),
                        onChanged: (_) => _onVoucherSearchChanged(),
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Catalog Item Filter Chip / Button
                    _buildItemFilterChip(),
                    const SizedBox(width: 16),

                    _buildSortToggle(),
                    if (displayList.any((b) => b.items.isNotEmpty)) ...[
                      const SizedBox(width: 8),
                      _buildGlobalExpandToggle(
                        voucherKeys: displayList
                            .where((b) => b.items.isNotEmpty)
                            .map((b) => _voucherKey(b))
                            .toSet(),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Text(
                      'Total: Rs. ${_currency.format(totalInvoiced)} (${searched.length} bills)',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF0F766E)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),

              // 7 Invoice Series Filter Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    const Text('Series: ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey)),
                    const SizedBox(width: 4),
                    _buildSubChip('All', _invoiceSeriesFilter, (val) => setState(() => _invoiceSeriesFilter = val)),
                    const SizedBox(width: 4),
                    _buildSubChip('Main', _invoiceSeriesFilter, (val) => setState(() => _invoiceSeriesFilter = val)),
                    const SizedBox(width: 4),
                    _buildSubChip('Online', _invoiceSeriesFilter, (val) => setState(() => _invoiceSeriesFilter = val)),
                    const SizedBox(width: 4),
                    _buildSubChip('Amazon', _invoiceSeriesFilter, (val) => setState(() => _invoiceSeriesFilter = val)),
                    const SizedBox(width: 4),
                    _buildSubChip('Flipkart', _invoiceSeriesFilter, (val) => setState(() => _invoiceSeriesFilter = val)),
                    const SizedBox(width: 4),
                    _buildSubChip('Toolsvilla', _invoiceSeriesFilter, (val) => setState(() => _invoiceSeriesFilter = val)),
                    const SizedBox(width: 4),
                    _buildSubChip('Meesho', _invoiceSeriesFilter, (val) => setState(() => _invoiceSeriesFilter = val)),
                    const SizedBox(width: 4),
                    _buildSubChip('Mobile', _invoiceSeriesFilter, (val) => setState(() => _invoiceSeriesFilter = val)),
                    const SizedBox(width: 4),
                    _buildSubChip('Manual', _invoiceSeriesFilter, (val) => setState(() => _invoiceSeriesFilter = val)),
                  ],
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: displayList.isEmpty
              ? _buildEmptyState('No invoices found matching the current date, series, or item filters.')
              : ListView.separated(
                  addAutomaticKeepAlives: false,
                  padding: const EdgeInsets.all(12),
                  itemCount: displayList.length,
                  separatorBuilder: (ctx, i) => const SizedBox(height: 6),
                  itemBuilder: (ctx, i) => _buildVoucherCard(displayList[i]),
                ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 1: SALE RETURNS (CREDIT NOTES) WORKSPACE
  // Independent Date Filter + Main Return vs Online Ret + Catalog Item Search
  // ---------------------------------------------------------------------------
  Widget _buildReturnsTab() {
    final q = _searchVoucherCtrl.text.trim().toLowerCase();

    // 1. Filter by Series
    final seriesFiltered = _partyReturns.where((bill) {
      if (_returnSeriesFilter == 'All') return true;
      return bill.seriesName.toLowerCase() == _returnSeriesFilter.toLowerCase();
    }).toList();

    // 2. Filter by Catalog Item (if selected)
    final itemFiltered = seriesFiltered.where((bill) {
      if (_selectedCatalogItemName == null) return true;
      final target = _selectedCatalogItemName!.toLowerCase();
      return bill.items.any((i) =>
          i.itemName.toLowerCase().contains(target) ||
          i.description.toLowerCase().contains(target));
    }).toList();

    // 3. Search: Return #, Series, Item Name, Item Desc, Transport
    final searched = itemFiltered.where((bill) {
      if (q.isEmpty) return true;
      final matchVch = bill.voucherNo.toLowerCase().contains(q);
      final matchSeries = bill.seriesName.toLowerCase().contains(q);
      final matchItem = bill.items.any((i) =>
          i.itemName.toLowerCase().contains(q) ||
          i.description.toLowerCase().contains(q));
      final matchTransport = bill.transport.toLowerCase().contains(q) ||
          bill.vehicleNo.toLowerCase().contains(q);
      return matchVch || matchSeries || matchItem || matchTransport;
    }).toList();

    final displayList = _sortNewestFirst ? searched : searched.reversed.toList();
    final totalReturned = searched.fold(0.0, (sum, b) => sum + b.totalAmount);

    return Column(
      children: [
        // Returns Toolbar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          color: AppThemeService().headerBackgroundColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    // Dedicated Independent Date Filter Dropdown
                    _buildDateFilterDropdown(
                      selectedKey: _retDateFilterKey,
                      onChanged: (val) {
                        setState(() {
                          _retDateFilterKey = val;
                          _applyTabFilters();
                        });
                      },
                      onPickCustom: () => _pickCustomDateRangeForTab(1),
                    ),
                    const SizedBox(width: 10),

                    SizedBox(
                      width: ResponsiveLayout.value(
                        context,
                        mobile: 140,
                        tablet: 180,
                        desktop: 220,
                      ),
                      child: TextField(
                        controller: _searchVoucherCtrl,
                        decoration: InputDecoration(
                          hintText: 'Search return # or item...',
                          prefixIcon: const Icon(Icons.search, size: 16),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          isDense: true,
                        ),
                        onChanged: (_) => _onVoucherSearchChanged(),
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Catalog Item Filter Chip / Button
                    _buildItemFilterChip(),
                    const SizedBox(width: 16),

                    _buildSortToggle(),
                    if (displayList.any((b) => b.items.isNotEmpty)) ...[
                      const SizedBox(width: 8),
                      _buildGlobalExpandToggle(
                        voucherKeys: displayList
                            .where((b) => b.items.isNotEmpty)
                            .map((b) => _voucherKey(b))
                            .toSet(),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Text(
                      'Total Returned: Rs. ${_currency.format(totalReturned)} (${searched.length} returns)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.amber.shade900),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),

              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    const Text('Series: ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey)),
                    const SizedBox(width: 4),
                    _buildSubChip('All', _returnSeriesFilter, (val) => setState(() => _returnSeriesFilter = val)),
                    const SizedBox(width: 4),
                    _buildSubChip('Main Return', _returnSeriesFilter, (val) => setState(() => _returnSeriesFilter = val)),
                    const SizedBox(width: 4),
                    _buildSubChip('Online Ret', _returnSeriesFilter, (val) => setState(() => _returnSeriesFilter = val)),
                  ],
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: displayList.isEmpty
              ? _buildEmptyState('No sale returns recorded for this party matching the filters.')
              : ListView.separated(
                  addAutomaticKeepAlives: false,
                  padding: const EdgeInsets.all(12),
                  itemCount: displayList.length,
                  separatorBuilder: (ctx, i) => const SizedBox(height: 6),
                  itemBuilder: (ctx, i) => _buildVoucherCard(displayList[i]),
                ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 2: DELIVERY CHALLANS (STOCK DISPATCH) WORKSPACE
  // Pending for Bill Making vs Billed/Invoiced + Direct vs Delivery Series + Date Filter
  // ---------------------------------------------------------------------------
  Widget _buildChallansTab() {
    final q = _searchVoucherCtrl.text.trim().toLowerCase();
    final allChallans = _partyChallans;

    // Counts for status chips
    final pendingCount = allChallans.where((c) => c.isChallanPending).length;
    final billedCount = allChallans.where((c) => !c.isChallanPending).length;

    // 1. Filter by Status: All, Pending (for bill making), Billed (already referenced)
    final statusFiltered = allChallans.where((bill) {
      if (_chalStatusFilter == 'Pending') return bill.isChallanPending;
      if (_chalStatusFilter == 'Billed') return !bill.isChallanPending;
      return true;
    }).toList();

    // 2. Filter by Series: Direct vs Delivery Challan
    final seriesFiltered = statusFiltered.where((bill) {
      if (_challanSeriesFilter == 'All') return true;
      return bill.seriesName.toLowerCase() == _challanSeriesFilter.toLowerCase();
    }).toList();

    // 3. Filter by Catalog Item (if selected)
    final itemFiltered = seriesFiltered.where((bill) {
      if (_selectedCatalogItemName == null) return true;
      final target = _selectedCatalogItemName!.toLowerCase();
      return bill.items.any((i) =>
          i.itemName.toLowerCase().contains(target) ||
          i.description.toLowerCase().contains(target));
    }).toList();

    // 4. Search: Challan #, Series, Item Name, Item Desc, Billed Invoice #, E-Way, Transport
    final searched = itemFiltered.where((bill) {
      if (q.isEmpty) return true;
      final matchVch = bill.voucherNo.toLowerCase().contains(q);
      final matchSeries = bill.seriesName.toLowerCase().contains(q);
      final matchBilled = bill.billedInvoiceNo.toLowerCase().contains(q);
      final matchItem = bill.items.any((i) =>
          i.itemName.toLowerCase().contains(q) ||
          i.description.toLowerCase().contains(q));
      final matchEwb = bill.eWayBillNo.toLowerCase().contains(q);
      final matchTransport = bill.transport.toLowerCase().contains(q) ||
          bill.vehicleNo.toLowerCase().contains(q) ||
          bill.station.toLowerCase().contains(q) ||
          bill.grNo.toLowerCase().contains(q);
      return matchVch ||
          matchSeries ||
          matchItem ||
          matchBilled ||
          matchEwb ||
          matchTransport;
    }).toList();

    final displayList = _sortNewestFirst ? searched : searched.reversed.toList();
    final totalQty = searched.fold(0.0, (sum, b) => sum + b.totalQty);

    return Column(
      children: [
        // Information Banner
        Container(
          margin: const EdgeInsets.fromLTRB(14, 10, 14, 2),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.blue.shade50,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.blue.shade200),
          ),
          child: Row(
            children: [
              Icon(Icons.info_outline, color: Colors.blue.shade700, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Delivery Challans are warehouse material issues (goods dispatch). Pending challans are waiting for sales bill creation. Billed challans are already referenced into sales invoices.',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF1E3A8A)),
                ),
              ),
            ],
          ),
        ),

        // Challans Toolbar: Date Dropdown, Search, Item Filter, Status & Series Chips
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          color: AppThemeService().headerBackgroundColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    // Dedicated Independent Date Filter Dropdown
                    _buildDateFilterDropdown(
                      selectedKey: _chalDateFilterKey,
                      onChanged: (val) {
                        setState(() {
                          _chalDateFilterKey = val;
                          _applyTabFilters();
                        });
                      },
                      onPickCustom: () => _pickCustomDateRangeForTab(2),
                    ),
                    const SizedBox(width: 10),

                    SizedBox(
                      width: ResponsiveLayout.value(
                        context,
                        mobile: 140,
                        tablet: 180,
                        desktop: 220,
                      ),
                      child: TextField(
                        controller: _searchVoucherCtrl,
                        decoration: InputDecoration(
                          hintText: 'Search challan # or item...',
                          prefixIcon: const Icon(Icons.search, size: 16),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          isDense: true,
                        ),
                        onChanged: (_) => _onVoucherSearchChanged(),
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Catalog Item Filter Chip / Button
                    _buildItemFilterChip(),
                    const SizedBox(width: 16),

                    _buildSortToggle(),
                    if (displayList.any((b) => b.items.isNotEmpty)) ...[
                      const SizedBox(width: 8),
                      _buildGlobalExpandToggle(
                        voucherKeys: displayList
                            .where((b) => b.items.isNotEmpty)
                            .map((b) => _voucherKey(b))
                            .toSet(),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Text(
                      'Total Qty: ${totalQty % 1 == 0 ? totalQty.toInt() : totalQty} units (${searched.length} challans)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.blue.shade800),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),

              // Status Filter Chips (Pending vs Billed) & Series Filter Chips (Direct vs Challan)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    // Status Filter Segment
                    const Text('Status: ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey)),
                    const SizedBox(width: 4),
                    ChoiceChip(
                      label: Text('All (${allChallans.length})', style: TextStyle(fontSize: 11, fontWeight: _chalStatusFilter == 'All' ? FontWeight.bold : FontWeight.normal)),
                      selected: _chalStatusFilter == 'All',
                      selectedColor: const Color(0xFF0F766E).withValues(alpha: 0.15),
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _chalStatusFilter = 'All'),
                    ),
                    const SizedBox(width: 4),
                    ChoiceChip(
                      avatar: const Icon(Icons.hourglass_top_rounded, size: 13, color: Color(0xFFB45309)),
                      label: Text('Pending for Billing ($pendingCount)', style: TextStyle(fontSize: 11, fontWeight: _chalStatusFilter == 'Pending' ? FontWeight.bold : FontWeight.normal, color: const Color(0xFFB45309))),
                      selected: _chalStatusFilter == 'Pending',
                      selectedColor: Colors.amber.shade100,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _chalStatusFilter = 'Pending'),
                    ),
                    const SizedBox(width: 4),
                    ChoiceChip(
                      avatar: const Icon(Icons.check_circle_outline, size: 13, color: Color(0xFF15803D)),
                      label: Text('Billed / Invoiced ($billedCount)', style: TextStyle(fontSize: 11, fontWeight: _chalStatusFilter == 'Billed' ? FontWeight.bold : FontWeight.normal, color: const Color(0xFF15803D))),
                      selected: _chalStatusFilter == 'Billed',
                      selectedColor: Colors.green.shade100,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _chalStatusFilter = 'Billed'),
                    ),

                    const SizedBox(width: 16),
                    const Text('| Series: ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey)),
                    const SizedBox(width: 4),
                    _buildSubChip('All', _challanSeriesFilter, (val) => setState(() => _challanSeriesFilter = val)),
                    const SizedBox(width: 4),
                    _buildSubChip('Challan', _challanSeriesFilter, (val) => setState(() => _challanSeriesFilter = val), label: 'Delivery Challan'),
                    const SizedBox(width: 4),
                    _buildSubChip('Direct', _challanSeriesFilter, (val) => setState(() => _challanSeriesFilter = val), label: 'Direct Challan'),
                  ],
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: displayList.isEmpty
              ? _buildEmptyState('No delivery challans recorded matching the selected status or filters.')
              : ListView.separated(
                  addAutomaticKeepAlives: false,
                  padding: const EdgeInsets.all(12),
                  itemCount: displayList.length,
                  separatorBuilder: (ctx, i) => const SizedBox(height: 6),
                  itemBuilder: (ctx, i) => _buildVoucherCard(displayList[i]),
                ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 3: ACCOUNT LEDGER (MATCHING BUSY STATEMENT - ZERO CHALLANS)
  // Shows Opening Balance, Total Debit, Total Credit, Closing Balance
  // Columns: Date | Type | Vch/Bill No | Particulars | Debit(Rs.) | Credit(Rs.) | Balance(Rs.)
  // ---------------------------------------------------------------------------
  Widget _buildLedgerTab() {
    final res = _statementResult;
    final allEntries = res?.entries ?? [];
    final q = _searchVoucherCtrl.text.trim().toLowerCase();

    // 1. Filter by type
    final typeFiltered = allEntries.where((e) {
      if (e.isOpeningBalance) return true;
      if (_ledgerTypeFilter == 'All') return true;
      if (_ledgerTypeFilter == 'Sale') return e.classification.isInvoice;
      if (_ledgerTypeFilter == 'Rcpt') return e.classification.isReceipt || e.classification.isPayment;
      if (_ledgerTypeFilter == 'SlRt') return e.classification.isSaleReturn;
      if (_ledgerTypeFilter == 'Purc') return e.classification.isPurchase || e.classification.isPurchaseReturn;
      if (_ledgerTypeFilter == 'Jour') return e.classification.isJournal;
      return true;
    }).toList();

    // 2. Filter by Catalog Item (if selected)
    final itemFiltered = typeFiltered.where((e) {
      if (_selectedCatalogItemName == null || e.isOpeningBalance) return true;
      final target = _selectedCatalogItemName!.toLowerCase();
      return e.bill?.items.any((i) =>
          i.itemName.toLowerCase().contains(target) ||
          i.description.toLowerCase().contains(target)) ?? false;
    }).toList();

    // 3. Search: Vch # OR Particulars OR Item Name/Desc OR E-Way/IRN/Transport in Bill!
    final searched = itemFiltered.where((e) {
      if (q.isEmpty || e.isOpeningBalance) return true;
      final matchVch = e.voucherNo.toLowerCase().contains(q);
      final matchPart = e.particulars.toLowerCase().contains(q);
      final bill = e.bill;
      final matchItem = bill?.items.any((i) =>
          i.itemName.toLowerCase().contains(q) ||
          i.description.toLowerCase().contains(q)) ?? false;
      final matchEwb = bill?.eWayBillNo.toLowerCase().contains(q) ?? false;
      final matchIrn = bill?.eInvIrn.toLowerCase().contains(q) ?? false;
      final matchTrans = (bill?.transport.toLowerCase().contains(q) ?? false) ||
          (bill?.vehicleNo.toLowerCase().contains(q) ?? false) ||
          (bill?.station.toLowerCase().contains(q) ?? false) ||
          (bill?.grNo.toLowerCase().contains(q) ?? false);
      return matchVch ||
          matchPart ||
          matchItem ||
          matchEwb ||
          matchIrn ||
          matchTrans;
    }).toList();

    final displayEntries = _sortNewestFirst ? searched.reversed.toList() : searched;
    final isMobile = ResponsiveLayout.isMobile(context);

    return Column(
      children: [
        // Financial Summary KPI (Compact bar by default to maximize vertical ledger space, expandable on tap)
        if (isMobile)
          (_kpiSummaryExpanded ? _buildMobileMetricCards(res) : _buildMobileCompactSummaryStrip(res))
        else
          (_kpiSummaryExpanded ? _buildDesktopMetricCards(res) : _buildDesktopCompactSummaryStrip(res)),

        // Ledger Toolbar: Date Dropdown, Search, Item Filter & Type Filter Chips
        if (isMobile)
          _buildMobileLedgerToolbar(displayEntries)
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: AppThemeService().headerBackgroundColor,
              border: Border(
                top: BorderSide(color: AppThemeService().borderColor),
                bottom: BorderSide(color: AppThemeService().borderColor),
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  // Financial Year & Date Range Selector
                  _buildDateFilterDropdown(
                    selectedKey: _ledgerDateFilterKey,
                    onChanged: (val) {
                      setState(() {
                        _ledgerDateFilterKey = val;
                        _applyTabFilters();
                      });
                    },
                    onPickCustom: () => _pickCustomDateRangeForTab(3),
                  ),
                  const SizedBox(width: 8),

                  // Search Box
                  SizedBox(
                    width: 170,
                    child: TextField(
                      controller: _searchVoucherCtrl,
                      decoration: InputDecoration(
                        hintText: 'Search vch #, item...',
                        prefixIcon: const Icon(Icons.search, size: 15),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                        isDense: true,
                      ),
                      onChanged: (_) => _onVoucherSearchChanged(),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Type Filter Pills
                  _buildSubChip('All', _ledgerTypeFilter, (val) => setState(() => _ledgerTypeFilter = val)),
                  const SizedBox(width: 4),
                  _buildSubChip('Sale', _ledgerTypeFilter, (val) => setState(() => _ledgerTypeFilter = val), label: 'Sale (Bills)'),
                  const SizedBox(width: 4),
                  _buildSubChip('Purc', _ledgerTypeFilter, (val) => setState(() => _ledgerTypeFilter = val), label: 'Purchases'),
                  const SizedBox(width: 4),
                  _buildSubChip('Rcpt', _ledgerTypeFilter, (val) => setState(() => _ledgerTypeFilter = val), label: 'Receipts/Payments'),
                  const SizedBox(width: 4),
                  _buildSubChip('SlRt', _ledgerTypeFilter, (val) => setState(() => _ledgerTypeFilter = val), label: 'Returns'),
                  const SizedBox(width: 4),
                  _buildSubChip('Jour', _ledgerTypeFilter, (val) => setState(() => _ledgerTypeFilter = val), label: 'Journal'),
                  const SizedBox(width: 8),

                  // Catalog Item Filter Chip / Button
                  _buildItemFilterChip(),
                  const SizedBox(width: 8),

                  _buildSortToggle(),
                  if (displayEntries.any((e) => e.bill != null && e.bill!.items.isNotEmpty)) ...[
                    const SizedBox(width: 8),
                    _buildGlobalExpandToggle(
                      voucherKeys: displayEntries
                          .where((e) => e.bill != null && e.bill!.items.isNotEmpty)
                          .map((e) => _voucherKey(e.bill!))
                          .toSet(),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.grey.shade300, width: 0.8),
                    ),
                    child: Text(
                      '${displayEntries.length} entries',
                      style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey.shade700, fontSize: 10.5),
                    ),
                  ),
                ],
              ),
            ),
          ),

        Expanded(
          child: displayEntries.isEmpty
              ? _buildEmptyState('No financial transactions in this period matching the filters.')
              : ListView.separated(
                  addAutomaticKeepAlives: false,
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                  itemCount: displayEntries.length,
                  separatorBuilder: (ctx, i) => const SizedBox(height: 3),
                  itemBuilder: (ctx, i) => _buildLedgerEntryRow(displayEntries[i]),
                ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // HELPER WIDGETS FOR CARDS, CHIPS, AND ROWS
  // ---------------------------------------------------------------------------
  Widget _buildVoucherMetaBadges(PartyBill bill) {
    if (!bill.hasEWayBill && !bill.hasEInvoice && !bill.hasTransportDetails && !bill.hasSundries) {
      return const SizedBox();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (bill.hasCartage)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFE0F2FE),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0xFFBAE6FD)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.local_shipping_outlined, size: 11, color: Color(0xFF0369A1)),
                  const SizedBox(width: 4),
                  Text(
                    'Cartage: Rs. ${_currency.format(bill.cartageAmount)}',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF0369A1)),
                  ),
                ],
              ),
            ),
          if (bill.hasFreight)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFF3E8FF),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0xFFE9D5FF)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.flight_takeoff_rounded, size: 11, color: Color(0xFF7E22CE)),
                  const SizedBox(width: 4),
                  Text(
                    'Freight: Rs. ${_currency.format(bill.freightAmount)}',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF7E22CE)),
                  ),
                ],
              ),
            ),
          if (bill.hasDiscount)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.discount_outlined, size: 11, color: Color(0xFFB45309)),
                  const SizedBox(width: 4),
                  Text(
                    'Discount: Rs. ${_currency.format(bill.discountAmount)}',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFB45309)),
                  ),
                ],
              ),
            ),
          if (bill.hasEWayBill)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.25)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.receipt_long_rounded, size: 11, color: Color(0xFF0F766E)),
                  const SizedBox(width: 4),
                  Text(
                    'E-Way: ${bill.eWayBillNo}${bill.eWayBillDate.isNotEmpty ? " (${bill.eWayBillDate})" : ""}',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF0F766E)),
                  ),
                ],
              ),
            ),
          if (bill.hasEInvoice)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('IRN', style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: Colors.white)),
                  const SizedBox(width: 4),
                  Text(
                    bill.eInvIrn.length > 14 ? '${bill.eInvIrn.substring(0, 14)}...' : bill.eInvIrn,
                    style: const TextStyle(fontSize: 9.5, color: Colors.white, fontFamily: 'monospace'),
                  ),
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: bill.eInvIrn));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('IRN copied to clipboard!'), duration: Duration(seconds: 1)),
                      );
                    },
                    child: const Icon(Icons.copy, size: 10, color: Colors.white70),
                  ),
                ],
              ),
            ),
          if (bill.transport.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: Colors.blue.shade200),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.local_shipping_outlined, size: 11, color: Colors.blue.shade800),
                  const SizedBox(width: 4),
                  Text(
                    'Transport: ${bill.transport}${bill.vehicleNo.isNotEmpty ? " (${bill.vehicleNo})" : ""}',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.blue.shade900),
                  ),
                ],
              ),
            ),
          if (bill.grNo.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Text(
                'GR/LR: ${bill.grNo}${bill.grDate.isNotEmpty ? " (${bill.grDate})" : ""}',
                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: Colors.grey.shade800),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildVoucherItemsList(PartyBill bill, {bool isNarrow = false, PartyBillItem? matchedFilterItem}) {
    if (bill.items.isEmpty) {
      return Text(
        'No item details recorded',
        style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: Colors.grey.shade500),
      );
    }

    final itemsToDisplay = bill.items.length > 4 ? bill.items.take(3).toList() : bill.items;
    final remainingCount = bill.items.length - itemsToDisplay.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...itemsToDisplay.map((item) {
          final isMatched = matchedFilterItem != null && item.itemName.toLowerCase().contains(matchedFilterItem.itemName.toLowerCase());
          return _buildVoucherItemRow(item, isMatched: isMatched);
        }),
        if (remainingCount > 0)
          InkWell(
            onTap: () => _openBillModal(bill),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '+ $remainingCount more item(s)...',
                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF0F766E)),
                  ),
                  const SizedBox(width: 4),
                  const Text('(Click Open to view all)', style: TextStyle(fontSize: 10, color: Colors.grey)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildVoucherItemRow(PartyBillItem item, {bool isMatched = false}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: isMatched ? const Color(0xFF0F766E).withValues(alpha: 0.06) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: isMatched ? const Color(0xFF0F766E).withValues(alpha: 0.25) : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${item.sNo}. ${item.itemName}',
                      style: TextStyle(
                        fontWeight: isMatched ? FontWeight.bold : FontWeight.w600,
                        fontSize: 11.5,
                        color: isMatched ? const Color(0xFF0F766E) : const Color(0xFF0F172A),
                      ),
                    ),
                    if (item.hsnCode.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.blueGrey.shade50,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: Colors.blueGrey.shade200),
                        ),
                        child: Text(
                          'HSN: ${item.hsnCode}',
                          style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.blueGrey.shade700),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${item.qty % 1 == 0 ? item.qty.toInt() : item.qty} ${item.unit}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5),
              ),
              if (item.rate > 0) ...[
                const SizedBox(width: 4),
                Text(
                  '@ Rs. ${_currency.format(item.rate)}',
                  style: TextStyle(fontSize: 10.5, color: Colors.grey.shade700),
                ),
              ],
              if (item.amount > 0) ...[
                const SizedBox(width: 6),
                Text(
                  'Rs. ${_currency.format(item.amount)}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFF0F172A)),
                ),
              ],
            ],
          ),
          if (item.hasDescription) ...[
            const SizedBox(height: 3),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0xFFFDE68A), width: 0.8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(Icons.notes_rounded, size: 12, color: Color(0xFFB45309)),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      item.description.trim(),
                      style: const TextStyle(
                        fontSize: 10,
                        height: 1.3,
                        color: Color(0xFF78350F),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildVoucherCard(PartyBill bill) {
    final cls = bill.classification;
    final isDirect = bill.seriesName.toLowerCase().contains('direct') || bill.badgeText.contains('DIRECT');

    Color badgeBg;
    Color badgeFg;
    String badgeTitle = cls.badgeText;

    if (cls.isInvoice) {
      badgeBg = const Color(0xFF0F766E).withValues(alpha: 0.1);
      badgeFg = const Color(0xFF0F766E);
    } else if (cls.isChallan) {
      badgeTitle = isDirect ? 'DIRECT CHALLAN' : 'DELIVERY CHALLAN';
      badgeBg = isDirect ? Colors.amber.shade100 : Colors.blue.shade100;
      badgeFg = isDirect ? Colors.amber.shade900 : const Color(0xFF1D4ED8);
    } else if (cls.isSaleReturn) {
      badgeBg = Colors.amber.shade50;
      badgeFg = Colors.amber.shade900;
    } else {
      badgeBg = Colors.purple.shade50;
      badgeFg = Colors.purple.shade800;
    }

    // Check if an item matches the active catalog filter
    PartyBillItem? matchedFilterItem;
    if (_selectedCatalogItemName != null) {
      final target = _selectedCatalogItemName!.toLowerCase();
      matchedFilterItem = bill.items.where((i) => i.itemName.toLowerCase().contains(target)).firstOrNull;
    }
    final hasMatchedItem = matchedFilterItem != null;
    final isExpanded = _isVoucherExpanded(bill, hasMatchedItem: hasMatchedItem);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE5E5EA), width: 0.8),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 620;

          if (isNarrow) {
            return Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Line 1: Date badge + Type badge + Vch# + Amount
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Column(
                          children: [
                            Text(
                              DateFormat('dd').format(bill.date),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                            ),
                            Text(
                              DateFormat('MMM').format(bill.date).toUpperCase(),
                              style: const TextStyle(fontSize: 8.5, color: Colors.grey),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 4,
                              runSpacing: 3,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: badgeBg,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    badgeTitle,
                                    style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: badgeFg),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Colors.grey.shade100,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: Colors.grey.shade300),
                                  ),
                                  child: Text(
                                    bill.seriesName,
                                    style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w600, color: Colors.grey.shade700),
                                  ),
                                ),
                                Text(
                                  '#${bill.voucherNo}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                if (cls.isChallan)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: bill.isChallanPending ? Colors.amber.shade50 : Colors.green.shade50,
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(color: bill.isChallanPending ? Colors.amber.shade300 : Colors.green.shade300),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          bill.isChallanPending ? Icons.hourglass_top_rounded : Icons.check_circle_outline,
                                          size: 10,
                                          color: bill.isChallanPending ? const Color(0xFFB45309) : const Color(0xFF15803D),
                                        ),
                                        const SizedBox(width: 2),
                                        Text(
                                          bill.isChallanPending ? 'PENDING' : 'BILLED',
                                          style: TextStyle(
                                            fontSize: 8.5,
                                            fontWeight: FontWeight.bold,
                                            color: bill.isChallanPending ? const Color(0xFFB45309) : const Color(0xFF15803D),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            if (bill.refChallanNos.isNotEmpty && bill.refChallanNos != bill.voucherNo)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '(Challan: ${bill.refChallanNos})',
                                  style: TextStyle(fontSize: 10.5, color: Colors.blue.shade700, fontWeight: FontWeight.w500),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Amount
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (!cls.isChallan) ...[
                            Text(
                              'Rs. ${_currency.format(bill.totalAmount)}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: cls.isSale ? const Color(0xFF0F766E) : (cls.isSaleReturn ? Colors.amber.shade900 : Colors.purple.shade800),
                              ),
                            ),
                            if (bill.hasGst)
                              Text(
                                'GST: Rs. ${_currency.format(bill.taxAmount)}',
                                style: TextStyle(fontSize: 8.5, color: Colors.grey.shade600),
                              ),
                          ] else ...[
                            Text(
                              '${bill.totalQty % 1 == 0 ? bill.totalQty.toInt() : bill.totalQty} units',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            if (bill.totalAmount > 0)
                              Text(
                                'Est: Rs. ${_currency.format(bill.totalAmount)}',
                                style: TextStyle(fontSize: 9, color: Colors.grey.shade600),
                              ),
                          ],
                        ],
                      ),
                    ],
                  ),

                  // Metadata Badges (E-Way, IRN, Transport)
                  _buildVoucherMetaBadges(bill),
                  const SizedBox(height: 4),

                  // Line Items List with 4-Line Descriptions
                  if (isExpanded) ...[
                    _buildVoucherItemsList(bill, isNarrow: true, matchedFilterItem: matchedFilterItem),
                    const SizedBox(height: 6),
                  ],

                  const Divider(height: 1),
                  const SizedBox(height: 6),
                  // Footer with item count on left and View PDF & Open buttons on right
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildItemDropdownButton(
                        itemCount: bill.itemCount,
                        isExpanded: isExpanded,
                        onToggle: () => _toggleVoucherExpanded(bill),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => _viewPdfModal(
                              title: '${cls.busyTypeCode}_${bill.voucherNo}',
                              pdfBytesBuilder: () => PartyBillPdfService.generateBillPdf(bill),
                            ),
                            icon: const Icon(Icons.picture_as_pdf_outlined, size: 13),
                            label: const Text('PDF', style: TextStyle(fontSize: 11)),
                          ),
                          const SizedBox(width: 6),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0F766E),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => _openBillModal(bill),
                            icon: const Icon(Icons.receipt_outlined, size: 13),
                            label: const Text('Open', style: TextStyle(fontSize: 11)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            );
          }

          // Desktop layout (constraints.maxWidth >= 620)
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Date Badge
                    Container(
                      width: 50,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Column(
                        children: [
                          Text(
                            DateFormat('dd').format(bill.date),
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          Text(
                            DateFormat('MMM').format(bill.date).toUpperCase(),
                            style: const TextStyle(fontSize: 9, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Voucher Details Header
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: badgeBg,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  badgeTitle,
                                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: badgeFg),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: Colors.grey.shade300),
                                ),
                                child: Text(
                                  bill.seriesName,
                                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: Colors.grey.shade700),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '#${bill.voucherNo}',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                              ),
                              if (cls.isChallan) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: bill.isChallanPending ? Colors.amber.shade50 : Colors.green.shade50,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: bill.isChallanPending ? Colors.amber.shade300 : Colors.green.shade300),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        bill.isChallanPending ? Icons.hourglass_top_rounded : Icons.check_circle_outline,
                                        size: 10.5,
                                        color: bill.isChallanPending ? const Color(0xFFB45309) : const Color(0xFF15803D),
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        bill.isChallanPending ? 'PENDING FOR BILL' : 'BILLED (Inv #${bill.billedInvoiceNo})',
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          color: bill.isChallanPending ? const Color(0xFFB45309) : const Color(0xFF15803D),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              if (bill.refChallanNos.isNotEmpty && bill.refChallanNos != bill.voucherNo) ...[
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    '(Challan: ${bill.refChallanNos})',
                                    style: TextStyle(fontSize: 11, color: Colors.blue.shade700, fontWeight: FontWeight.w500),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          _buildVoucherMetaBadges(bill),
                        ],
                      ),
                    ),

                    // Financial / Qty Summary
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (!cls.isChallan) ...[
                          Text(
                            'Rs. ${_currency.format(bill.totalAmount)}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: cls.isSale ? const Color(0xFF0F766E) : (cls.isSaleReturn ? Colors.amber.shade900 : Colors.purple.shade800),
                            ),
                          ),
                          if (bill.hasGst)
                            Text(
                              'Taxable: Rs. ${_currency.format(bill.taxableAmount > 0 ? bill.taxableAmount : bill.subtotal)} | GST: Rs. ${_currency.format(bill.taxAmount)}',
                              style: TextStyle(fontSize: 9.5, color: Colors.grey.shade600),
                            ),
                        ] else ...[
                          Text(
                            'Qty: ${bill.totalQty % 1 == 0 ? bill.totalQty.toInt() : bill.totalQty} units',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                          ),
                          if (bill.totalAmount > 0)
                            Text(
                              'Est: Rs. ${_currency.format(bill.totalAmount)}',
                              style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
                            ),
                        ],
                        const SizedBox(height: 2),
                        _buildItemDropdownButton(
                          itemCount: bill.itemCount,
                          isExpanded: isExpanded,
                          onToggle: () => _toggleVoucherExpanded(bill),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),

                    // Action Buttons: View PDF, Open
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _viewPdfModal(
                        title: '${cls.busyTypeCode}_${bill.voucherNo}',
                        pdfBytesBuilder: () => PartyBillPdfService.generateBillPdf(bill),
                      ),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 14),
                      label: const Text('View PDF', style: TextStyle(fontSize: 11)),
                    ),
                    const SizedBox(width: 6),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _openBillModal(bill),
                      icon: const Icon(Icons.receipt_outlined, size: 14),
                      label: const Text('Open', style: TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
                if (isExpanded) ...[
                  const SizedBox(height: 6),
                  _buildVoucherItemsList(bill, isNarrow: false, matchedFilterItem: matchedFilterItem),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildLedgerEntryRow(PartyLedgerEntry entry) {
    if (entry.isOpeningBalance) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFCBD5E1)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFF475569),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                'OpBal',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Opening Balance brought forward (As on ${_dateFormat.format(entry.date)})',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF334155)),
              ),
            ),
            Text(
              'Rs. ${_currency.format(entry.balance.abs())} ${entry.balance >= 0 ? "Dr" : "Cr"}',
              style: GoogleFonts.robotoMono(
                fontWeight: FontWeight.bold,
                fontSize: 13.5,
                color: entry.balance >= 0 ? const Color(0xFF0F766E) : const Color(0xFFB45309),
              ),
            ),
          ],
        ),
      );
    }

    final bill = entry.bill;
    final cls = entry.classification;
    final isBank = _selectedParty?.partyType == 'Bank';

    Color typeBg;
    Color typeFg;
    if (cls.isInvoice) {
      typeBg = const Color(0xFF0F766E).withValues(alpha: 0.1);
      typeFg = const Color(0xFF0F766E);
    } else if (cls.isReceipt) {
      typeBg = Colors.green.shade50;
      typeFg = Colors.green.shade800;
    } else if (cls.isPayment) {
      typeBg = Colors.blue.shade50;
      typeFg = Colors.blue.shade800;
    } else if (cls.isSaleReturn) {
      typeBg = Colors.amber.shade50;
      typeFg = Colors.amber.shade900;
    } else if (cls.isJournal) {
      typeBg = Colors.indigo.shade50;
      typeFg = Colors.indigo.shade800;
    } else {
      typeBg = Colors.purple.shade50;
      typeFg = Colors.purple.shade800;
    }

    // Check if an item matches catalog filter or search
    PartyBillItem? matchedFilterItem;
    if (_selectedCatalogItemName != null && bill != null) {
      final target = _selectedCatalogItemName!.toLowerCase();
      matchedFilterItem = bill.items
          .where((i) =>
              i.itemName.toLowerCase().contains(target) ||
              i.description.toLowerCase().contains(target))
          .firstOrNull;
    }
    final hasMatchedItem = matchedFilterItem != null;
    final isExpanded = bill != null && _isVoucherExpanded(bill, hasMatchedItem: hasMatchedItem);

    return Card(
      elevation: 0,
      color: AppThemeService().cardBackgroundColor,
      margin: const EdgeInsets.symmetric(vertical: 2.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: AppThemeService().borderColor, width: 0.8),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 620;

          if (isNarrow) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Line 1: Date + Type Badge + Vch # + Debit/Credit Amount
                  Row(
                    children: [
                      Container(
                        width: 40,
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        decoration: BoxDecoration(
                          color: AppThemeService().inputFillColor,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Column(
                          children: [
                            Text(
                              DateFormat('dd').format(entry.date),
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: AppThemeService().primaryTextColor),
                            ),
                            Text(
                              DateFormat('MMM').format(entry.date).toUpperCase(),
                              style: TextStyle(fontSize: 8, color: AppThemeService().secondaryTextColor),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: typeBg,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          cls.busyTypeCode,
                          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: typeFg),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '#${entry.voucherNo}',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: AppThemeService().primaryTextColor),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (isBank) ...[
                        if (entry.debit > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.green.shade50,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.green.shade200),
                            ),
                            child: Text(
                              '+ Rs. ${_currency.format(entry.debit)} IN',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFF15803D)),
                            ),
                          )
                        else if (entry.credit > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.red.shade200),
                            ),
                            child: Text(
                              '- Rs. ${_currency.format(entry.credit)} OUT',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFFB91C1C)),
                            ),
                          ),
                      ] else ...[
                        if (entry.debit > 0)
                          Text(
                            'Dr Rs. ${_currency.format(entry.debit)}',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Color(0xFF0F766E)),
                          )
                        else if (entry.credit > 0)
                          Text(
                            'Cr Rs. ${_currency.format(entry.credit)}',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Color(0xFF9333EA)),
                          ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),

                  // Line 2: Particulars & Items dropdown button
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          entry.particulars,
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppThemeService().primaryTextColor),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (bill != null && bill.items.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        _buildItemDropdownButton(
                          itemCount: bill.items.length,
                          isExpanded: isExpanded,
                          onToggle: () => _toggleVoucherExpanded(bill),
                        ),
                      ],
                    ],
                  ),
                  if (entry.refChallanNos.isNotEmpty && entry.refChallanNos != entry.voucherNo)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        'Note: ${entry.refChallanNos}',
                        style: TextStyle(fontSize: 10.5, fontStyle: FontStyle.italic, color: AppThemeService().secondaryTextColor),
                      ),
                    ),
                  if (bill != null && isExpanded) ...[
                    const SizedBox(height: 4),
                    _buildVoucherMetaBadges(bill),
                    _buildVoucherItemsList(bill, isNarrow: true, matchedFilterItem: matchedFilterItem),
                  ],
                  const SizedBox(height: 5),
                  const Divider(height: 1),
                  const SizedBox(height: 5),

                  // Line 3: Closing Balance on Left, Action buttons on Right
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isBank
                            ? 'Bal: Rs. ${_currency.format(entry.balance.abs())} ${entry.balance >= 0 ? "Bank" : "OD"}'
                            : 'Bal: Rs. ${_currency.format(entry.balance.abs())} ${entry.balance >= 0 ? "Dr" : "Cr"}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11.5,
                          color: entry.balance >= 0 ? AppThemeService().primaryTextColor : const Color(0xFFB45309),
                        ),
                      ),
                      if (bill != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.all(4),
                              constraints: const BoxConstraints(),
                              tooltip: 'View PDF',
                              icon: const Icon(Icons.picture_as_pdf_outlined, size: 16, color: Color(0xFF0F766E)),
                              onPressed: () => _viewPdfModal(
                                title: 'Bill_${bill.voucherNo}',
                                pdfBytesBuilder: () => PartyBillPdfService.generateBillPdf(bill),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.all(4),
                              constraints: const BoxConstraints(),
                              tooltip: 'Open Bill Details',
                              icon: const Icon(Icons.receipt_outlined, size: 16, color: Color(0xFF0F766E)),
                              onPressed: () => _openBillModal(bill),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            );
          }

          // Desktop layout (constraints.maxWidth >= 620)
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // Date
                    Container(
                      width: 50,
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      decoration: BoxDecoration(
                        color: AppThemeService().inputFillColor,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Column(
                        children: [
                          Text(
                            DateFormat('dd').format(entry.date),
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppThemeService().primaryTextColor),
                          ),
                          Text(
                            DateFormat('MMM').format(entry.date).toUpperCase(),
                            style: TextStyle(fontSize: 9, color: AppThemeService().secondaryTextColor),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Type Badge (Short BUSY code e.g. Sale, Rcpt, SlRt)
                    Container(
                      width: 52,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: typeBg,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        cls.busyTypeCode,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: typeFg),
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Voucher # & Particulars
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                '#${entry.voucherNo}',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppThemeService().primaryTextColor),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: AppThemeService().inputFillColor,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: AppThemeService().borderColor),
                                ),
                                child: Text(
                                  cls.seriesName,
                                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: AppThemeService().secondaryTextColor),
                                ),
                              ),
                              if (bill != null && bill.items.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                _buildItemDropdownButton(
                                  itemCount: bill.items.length,
                                  isExpanded: isExpanded,
                                  onToggle: () => _toggleVoucherExpanded(bill),
                                ),
                              ],
                              if (entry.refChallanNos.isNotEmpty && entry.refChallanNos != entry.voucherNo) ...[
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    '(Challan/Note: ${entry.refChallanNos})',
                                    style: TextStyle(fontSize: 10.5, color: Colors.blue.shade700, fontWeight: FontWeight.w500),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            entry.particulars,
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppThemeService().primaryTextColor),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),

                    // Debit / In Column
                    Expanded(
                      flex: 2,
                      child: isBank
                          ? (entry.debit > 0
                              ? Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.green.shade50,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '+ Rs. ${_currency.format(entry.debit)}',
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF15803D)),
                                  ),
                                )
                              : const Text('-', textAlign: TextAlign.right, style: TextStyle(color: Colors.grey)))
                          : Text(
                              entry.debit > 0 ? 'Rs. ${_currency.format(entry.debit)}' : '-',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontWeight: entry.debit > 0 ? FontWeight.bold : FontWeight.normal,
                                fontSize: 12.5,
                                color: entry.debit > 0 ? const Color(0xFF0F766E) : Colors.grey.shade400,
                              ),
                            ),
                    ),
                    const SizedBox(width: 12),

                    // Credit / Out Column
                    Expanded(
                      flex: 2,
                      child: isBank
                          ? (entry.credit > 0
                              ? Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.red.shade50,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '- Rs. ${_currency.format(entry.credit)}',
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFFB91C1C)),
                                  ),
                                )
                              : const Text('-', textAlign: TextAlign.right, style: TextStyle(color: Colors.grey)))
                          : Text(
                              entry.credit > 0 ? 'Rs. ${_currency.format(entry.credit)}' : '-',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontWeight: entry.credit > 0 ? FontWeight.bold : FontWeight.normal,
                                fontSize: 12.5,
                                color: entry.credit > 0 ? const Color(0xFF9333EA) : Colors.grey.shade400,
                              ),
                            ),
                    ),
                    const SizedBox(width: 14),

                    // Balance Column
                    Expanded(
                      flex: 2,
                      child: Text(
                        isBank
                            ? 'Rs. ${_currency.format(entry.balance.abs())} ${entry.balance >= 0 ? "Bank" : "OD"}'
                            : 'Rs. ${_currency.format(entry.balance.abs())} ${entry.balance >= 0 ? "Dr" : "Cr"}',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                          color: entry.balance >= 0 ? AppThemeService().primaryTextColor : const Color(0xFFB45309),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Action: View PDF & Open Bill
                    if (bill != null) ...[
                      IconButton(
                        tooltip: 'View PDF (In-App Preview)',
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 16, color: Color(0xFF0F766E)),
                        onPressed: () => _viewPdfModal(
                          title: 'Bill_${bill.voucherNo}',
                          pdfBytesBuilder: () => PartyBillPdfService.generateBillPdf(bill),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Open Bill Details',
                        icon: const Icon(Icons.receipt_outlined, size: 16, color: Color(0xFF0F766E)),
                        onPressed: () => _openBillModal(bill),
                      ),
                    ],
                  ],
                ),
                if (bill != null && isExpanded) ...[
                  const SizedBox(height: 6),
                  _buildVoucherMetaBadges(bill),
                  _buildVoucherItemsList(bill, isNarrow: false, matchedFilterItem: matchedFilterItem),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSubChip(String key, String selectedValue, ValueChanged<String> onSelected, {String? label}) {
    final isSelected = selectedValue == key;
    return InkWell(
      onTap: () => onSelected(key),
      borderRadius: BorderRadius.circular(6),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
        decoration: BoxDecoration(
          color: isSelected ? AppThemeService().tabSelectedColor : AppThemeService().inputFillColor,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected ? AppThemeService().tabSelectedColor : AppThemeService().borderColor,
            width: 0.8,
          ),
        ),
        child: Text(
          label ?? key,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? AppThemeService().tabSelectedTextColor : AppThemeService().primaryTextColor,
          ),
        ),
      ),
    );
  }

  Widget _buildSortToggle() {
    return Row(
      children: [
        IconButton(
          tooltip: _sortNewestFirst ? 'Sorting: Newest First (Click for Chronological)' : 'Sorting: Chronological Oldest First',
          icon: Icon(
            _sortNewestFirst ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
            size: 18,
            color: AppThemeService().tabIndicatorColor,
          ),
          onPressed: () => setState(() => _sortNewestFirst = !_sortNewestFirst),
        ),
        Text(
          _sortNewestFirst ? 'Newest' : 'Chronological',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppThemeService().tabIndicatorColor),
        ),
      ],
    );
  }

  Widget _buildItemDropdownButton({
    required int itemCount,
    required bool isExpanded,
    required VoidCallback onToggle,
  }) {
    return InkWell(
      onTap: onToggle,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: isExpanded ? const Color(0xFF0F766E).withValues(alpha: 0.1) : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isExpanded ? const Color(0xFF0F766E).withValues(alpha: 0.3) : const Color(0xFFCBD5E1),
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.inventory_2_outlined,
              size: 11.5,
              color: isExpanded ? const Color(0xFF0F766E) : const Color(0xFF475569),
            ),
            const SizedBox(width: 4),
            Text(
              '$itemCount ${itemCount == 1 ? "item" : "items"}',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: isExpanded ? const Color(0xFF0F766E) : const Color(0xFF334155),
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              isExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
              size: 14,
              color: isExpanded ? const Color(0xFF0F766E) : const Color(0xFF64748B),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGlobalExpandToggle({required Set<String> voucherKeys}) {
    final allExpanded = voucherKeys.isNotEmpty &&
        voucherKeys.every((k) => _expandedVoucherKeys.contains(k));

    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        side: BorderSide(color: Colors.grey.shade300),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      onPressed: () {
        setState(() {
          if (allExpanded) {
            _expandedVoucherKeys.removeAll(voucherKeys);
          } else {
            _expandedVoucherKeys.addAll(voucherKeys);
          }
        });
      },
      icon: Icon(
        allExpanded ? Icons.unfold_less_rounded : Icons.unfold_more_rounded,
        size: 14,
        color: const Color(0xFF0F766E),
      ),
      label: Text(
        allExpanded ? 'Hide All Items' : 'Show All Items',
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0F766E)),
      ),
    );
  }

  Widget _buildEmptyState(String message) {
    if (_isStatementPendingCloudSync && !Platform.isWindows) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.amber.shade900.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.cloud_sync_outlined, color: Colors.amber.shade400, size: 36),
              ),
              const SizedBox(height: 14),
              const Text(
                'Statement Pending PC Sync',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Full itemized vouchers for this party have not been uploaded to cloud yet.\nOpen Party Ledger on the BUSY PC workstation to sync automatically, or run "Cloud Sync All" on PC.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade400, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => _refreshDocumentsForCurrentParty(forceRefresh: true),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Check Cloud Again'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E293B),
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: Text(
        message,
        style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
      ),
    );
  }

  Widget _buildMetricCardContent({
    required String title,
    required String value,
    required String subtitle,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: 0.15),
            color.withValues(alpha: 0.05),
          ],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: color.withValues(alpha: 0.25),
          width: 1,
        ),
      ),
      child: Row(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: Colors.grey.shade700,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      value,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: color,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 9.5,
                        color: Colors.grey.shade500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
    );
  }

  Widget _buildDesktopCompactSummaryStrip(PartyStatementResult? res) {
    final isBank = _selectedParty?.partyType == 'Bank';
    final closingBal = res?.closingBalance ?? 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      color: AppThemeService().headerBackgroundColor,
      child: Row(
        children: [
          _buildCompactSummaryItem(
            'Opening',
            'Rs. ${_currency.format(res?.openingBalance.abs() ?? 0)} ${(res?.openingBalance ?? 0) >= 0 ? "Dr" : "Cr"}',
            const Color(0xFF475569),
            Icons.history_rounded,
          ),
          const SizedBox(width: 8),
          _buildCompactSummaryItem(
            isBank ? 'Inflow (+)' : 'Invoiced (Dr)',
            'Rs. ${_currency.format(res?.totalDebit ?? 0)}',
            const Color(0xFF0F766E),
            isBank ? Icons.arrow_downward_rounded : Icons.trending_up_rounded,
          ),
          const SizedBox(width: 8),
          _buildCompactSummaryItem(
            isBank ? 'Outflow (-)' : 'Receipts (Cr)',
            'Rs. ${_currency.format(res?.totalCredit ?? 0)}',
            const Color(0xFF9333EA),
            isBank ? Icons.arrow_upward_rounded : Icons.trending_down_rounded,
          ),
          const SizedBox(width: 8),
          _buildCompactSummaryItem(
            isBank ? 'Bank Bal' : 'Closing Bal',
            'Rs. ${_currency.format(closingBal.abs())} ${closingBal >= 0 ? "Dr" : "Cr"}',
            closingBal >= 0 ? const Color(0xFF16A34A) : const Color(0xFFD97706),
            Icons.account_balance_wallet_rounded,
            isHighlight: true,
          ),
          const Spacer(),
          Tooltip(
            message: 'Expand detailed KPI cards',
            child: InkWell(
              onTap: () => setState(() => _kpiSummaryExpanded = true),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.blueGrey.shade200, width: 0.8),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.expand_more_rounded, size: 15, color: Color(0xFF0F766E)),
                    SizedBox(width: 3),
                    Text('Detailed Cards', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF0F766E))),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactSummaryItem(String label, String value, Color color, IconData icon, {bool isHighlight = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isHighlight ? 0.12 : 0.05),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: isHighlight ? 0.35 : 0.15), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text('$label: ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color)),
          Text(
            value,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isHighlight ? FontWeight.w800 : FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopMetricCards(PartyStatementResult? res) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
      color: AppThemeService().headerBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _buildMetricCardContent(
                  title: 'Opening Balance (b/f)',
                  value: 'Rs. ${_currency.format(res?.openingBalance.abs() ?? 0)} ${(res?.openingBalance ?? 0) >= 0 ? "Dr" : "Cr"}',
                  subtitle: 'As on period start',
                  color: const Color(0xFF475569),
                  icon: Icons.history_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildMetricCardContent(
                  title: _selectedParty?.partyType == 'Bank' ? 'Total Money In (Deposits)' : 'Total Invoiced (Debit)',
                  value: 'Rs. ${_currency.format(res?.totalDebit ?? 0)}',
                  subtitle: _selectedParty?.partyType == 'Bank' ? 'Receipts / Inflows (+)' : 'Sales / Receivables (Dr)',
                  color: const Color(0xFF0F766E),
                  icon: _selectedParty?.partyType == 'Bank' ? Icons.arrow_downward_rounded : Icons.trending_up_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildMetricCardContent(
                  title: _selectedParty?.partyType == 'Bank' ? 'Total Money Out (Payments)' : 'Total Receipts / Ret (Credit)',
                  value: 'Rs. ${_currency.format(res?.totalCredit ?? 0)}',
                  subtitle: _selectedParty?.partyType == 'Bank' ? 'Payments / Outflows (-)' : 'Receipts / Returns (Cr)',
                  color: const Color(0xFF9333EA),
                  icon: _selectedParty?.partyType == 'Bank' ? Icons.arrow_upward_rounded : Icons.trending_down_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildMetricCardContent(
                  title: _selectedParty?.partyType == 'Bank' ? 'Bank / Cash Balance' : 'Closing Balance',
                  value: 'Rs. ${_currency.format(res?.closingBalance.abs() ?? 0)} ${(res?.closingBalance ?? 0) >= 0 ? "Dr" : "Cr"}',
                  subtitle: _selectedParty?.partyType == 'Bank'
                      ? ((res?.closingBalance ?? 0) >= 0 ? 'Available Bank Balance' : 'Overdraft (OD)')
                      : ((res?.closingBalance ?? 0) >= 0 ? 'Receivable from Party' : 'Payable to Party'),
                  color: (res?.closingBalance ?? 0) >= 0 ? const Color(0xFF16A34A) : const Color(0xFFD97706),
                  icon: Icons.account_balance_wallet_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: InkWell(
              onTap: () => setState(() => _kpiSummaryExpanded = false),
              borderRadius: BorderRadius.circular(4),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.expand_less_rounded, size: 14, color: Color(0xFF64748B)),
                    SizedBox(width: 2),
                    Text('Collapse to Compact Strip', style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileCompactSummaryStrip(PartyStatementResult? res) {
    final isBank = _selectedParty?.partyType == 'Bank';
    final closingBal = res?.closingBalance ?? 0;
    return InkWell(
      onTap: () => setState(() => _kpiSummaryExpanded = true),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        color: AppThemeService().headerBackgroundColor,
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildMiniStripPill(
                      'Op',
                      'Rs. ${_currency.format(res?.openingBalance.abs() ?? 0)} ${(res?.openingBalance ?? 0) >= 0 ? "Dr" : "Cr"}',
                      const Color(0xFF475569),
                    ),
                    const SizedBox(width: 4),
                    _buildMiniStripPill(
                      isBank ? 'In' : 'Dr',
                      'Rs. ${_currency.format(res?.totalDebit ?? 0)}',
                      const Color(0xFF0F766E),
                    ),
                    const SizedBox(width: 4),
                    _buildMiniStripPill(
                      isBank ? 'Out' : 'Cr',
                      'Rs. ${_currency.format(res?.totalCredit ?? 0)}',
                      const Color(0xFF9333EA),
                    ),
                    const SizedBox(width: 4),
                    _buildMiniStripPill(
                      isBank ? 'Bank' : 'Bal',
                      'Rs. ${_currency.format(closingBal.abs())} ${closingBal >= 0 ? "Dr" : "Cr"}',
                      closingBal >= 0 ? const Color(0xFF16A34A) : const Color(0xFFD97706),
                      isHighlight: true,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Icon(
                Icons.expand_more_rounded,
                size: 15,
                color: Color(0xFF0F766E),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMiniStripPill(String label, String value, Color color, {bool isHighlight = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isHighlight ? 0.12 : 0.06),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: color.withValues(alpha: isHighlight ? 0.35 : 0.15), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: color),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: isHighlight ? FontWeight.w800 : FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileMetricCards(PartyStatementResult? res) {
    final isBank = _selectedParty?.partyType == 'Bank';
    final closingBal = res?.closingBalance ?? 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      color: AppThemeService().headerBackgroundColor,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _buildCompactMobileMetricTile(
                  title: 'Opening (b/f)',
                  value: 'Rs. ${_currency.format(res?.openingBalance.abs() ?? 0)} ${(res?.openingBalance ?? 0) >= 0 ? "Dr" : "Cr"}',
                  color: const Color(0xFF475569),
                  icon: Icons.history_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildCompactMobileMetricTile(
                  title: isBank ? 'Inflows (+)' : 'Invoiced (Dr)',
                  value: 'Rs. ${_currency.format(res?.totalDebit ?? 0)}',
                  color: const Color(0xFF0F766E),
                  icon: isBank ? Icons.arrow_downward_rounded : Icons.trending_up_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: _buildCompactMobileMetricTile(
                  title: isBank ? 'Outflows (-)' : 'Receipts (Cr)',
                  value: 'Rs. ${_currency.format(res?.totalCredit ?? 0)}',
                  color: const Color(0xFF9333EA),
                  icon: isBank ? Icons.arrow_upward_rounded : Icons.trending_down_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildCompactMobileMetricTile(
                  title: isBank ? 'Bank Balance' : 'Closing Balance',
                  value: 'Rs. ${_currency.format(closingBal.abs())} ${closingBal >= 0 ? "Dr" : "Cr"}',
                  color: closingBal >= 0 ? const Color(0xFF16A34A) : const Color(0xFFD97706),
                  icon: Icons.account_balance_wallet_rounded,
                  highlight: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          InkWell(
            onTap: () => setState(() => _kpiSummaryExpanded = false),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.expand_less_rounded, size: 14, color: Color(0xFF64748B)),
                  SizedBox(width: 2),
                  Text('Collapse to Compact Strip', style: TextStyle(fontSize: 10, color: Color(0xFF64748B), fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactMobileMetricTile({
    required String title,
    required String value,
    required Color color,
    required IconData icon,
    bool highlight = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: highlight ? 0.12 : 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: color.withValues(alpha: highlight ? 0.35 : 0.18),
          width: 0.8,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.blueGrey.shade700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileLedgerToolbar(List<PartyLedgerEntry> displayEntries) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      color: AppThemeService().headerBackgroundColor,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 32,
                  child: TextField(
                    controller: _searchVoucherCtrl,
                    decoration: InputDecoration(
                      hintText: 'Search vch #, item...',
                      prefixIcon: const Icon(Icons.search, size: 15),
                      suffixIcon: _searchVoucherCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 13),
                              onPressed: () => setState(() => _searchVoucherCtrl.clear()),
                            )
                          : null,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      isDense: true,
                    ),
                    onChanged: (_) => _onVoucherSearchChanged(),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _buildDateFilterDropdown(
                selectedKey: _ledgerDateFilterKey,
                onChanged: (val) {
                  setState(() {
                    _ledgerDateFilterKey = val;
                    _applyTabFilters();
                  });
                },
                onPickCustom: () => _pickCustomDateRangeForTab(3),
              ),
              const SizedBox(width: 4),
              _buildSortToggle(),
            ],
          ),
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildSubChip('All', _ledgerTypeFilter, (val) => setState(() => _ledgerTypeFilter = val)),
                const SizedBox(width: 4),
                _buildSubChip('Sale', _ledgerTypeFilter, (val) => setState(() => _ledgerTypeFilter = val), label: 'Sale (Bills)'),
                const SizedBox(width: 4),
                _buildSubChip('Purc', _ledgerTypeFilter, (val) => setState(() => _ledgerTypeFilter = val), label: 'Purchases'),
                const SizedBox(width: 4),
                _buildSubChip('Rcpt', _ledgerTypeFilter, (val) => setState(() => _ledgerTypeFilter = val), label: 'Receipts/Payments'),
                const SizedBox(width: 4),
                _buildSubChip('SlRt', _ledgerTypeFilter, (val) => setState(() => _ledgerTypeFilter = val), label: 'Returns'),
                const SizedBox(width: 4),
                _buildSubChip('Jour', _ledgerTypeFilter, (val) => setState(() => _ledgerTypeFilter = val), label: 'Journal'),
                const SizedBox(width: 8),
                Text(
                  '${displayEntries.length} entries',
                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey.shade600, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// HOVERABLE PARTY ITEM
// ---------------------------------------------------------------------------
class _HoverablePartyItem extends StatefulWidget {
  final PartySummary party;
  final bool isSelected;
  final VoidCallback onTap;
  final NumberFormat currency;

  const _HoverablePartyItem({
    required this.party,
    required this.isSelected,
    required this.onTap,
    required this.currency,
  });

  @override
  State<_HoverablePartyItem> createState() => _HoverablePartyItemState();
}

class _HoverablePartyItemState extends State<_HoverablePartyItem> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(_isHovered ? 6.0 : 0.0, 0.0, 0.0),
        child: InkWell(
          onTap: widget.onTap,
          child: Container(
            color: widget.isSelected
                ? AppThemeService().tabSelectedSoftColor
                : (_isHovered ? AppThemeService().borderColor.withValues(alpha: 0.15) : Colors.transparent),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: widget.isSelected
                      ? AppThemeService().tabSelectedColor
                      : AppThemeService().inputFillColor,
                  child: Text(
                    widget.party.partyName.isNotEmpty
                        ? widget.party.partyName[0].toUpperCase()
                        : 'P',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: widget.isSelected ? AppThemeService().tabSelectedTextColor : AppThemeService().primaryTextColor,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.party.partyName,
                        style: TextStyle(
                          fontWeight: widget.isSelected ? FontWeight.bold : FontWeight.w600,
                          fontSize: 13,
                          color: widget.isSelected
                              ? AppThemeService().tabIndicatorColor
                              : AppThemeService().primaryTextColor,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: widget.party.partyType == 'Transport'
                                  ? Colors.amber.shade100
                                  : (widget.party.partyType == 'Expense'
                                      ? Colors.purple.shade100
                                      : (widget.party.partyType == 'Salary'
                                          ? Colors.teal.shade100
                                          : (widget.party.partyType == 'Sarafi'
                                              ? Colors.indigo.shade100
                                              : (widget.party.partyType == 'Bank'
                                                  ? Colors.cyan.shade100
                                                  : (widget.party.partyType == 'Supplier'
                                                      ? Colors.blue.shade100
                                                      : const Color(0xFF0F766E).withValues(alpha: 0.12)))))),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              widget.party.groupName.isNotEmpty ? widget.party.groupName : widget.party.partyType,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                color: widget.party.partyType == 'Transport'
                                    ? Colors.amber.shade900
                                    : (widget.party.partyType == 'Expense'
                                        ? Colors.purple.shade900
                                        : (widget.party.partyType == 'Salary'
                                            ? Colors.teal.shade900
                                            : (widget.party.partyType == 'Sarafi'
                                                ? Colors.indigo.shade900
                                                : (widget.party.partyType == 'Bank'
                                                    ? Colors.cyan.shade900
                                                    : (widget.party.partyType == 'Supplier'
                                                        ? Colors.blue.shade900
                                                        : const Color(0xFF0F766E)))))),
                              ),
                            ),
                          ),
                          if (widget.party.phone.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '• ${widget.party.phone}',
                                style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Rs. ${widget.currency.format(widget.party.totalDebit > 0 ? widget.party.totalDebit : widget.party.totalCredit)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: widget.party.netBalance >= 0
                            ? Colors.green.shade50
                            : Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        widget.party.netBalance >= 0 ? 'Dr' : 'Cr',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: widget.party.netBalance >= 0
                              ? Colors.green.shade800
                              : Colors.amber.shade900,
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
    );
  }
}

// ---------------------------------------------------------------------------
// PARTICULAR BILL DETAILS MODAL / VIEWER
// ---------------------------------------------------------------------------
class _BillDetailsModal extends StatelessWidget {
  final PartyBill bill;
  final String? selectedItemName;
  final VoidCallback onViewPdf;

  const _BillDetailsModal({
    required this.bill,
    this.selectedItemName,
    required this.onViewPdf,
  });

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat('#,##,##0.00', 'en_IN');
    final dateFormat = DateFormat('dd-MMM-yyyy');
    final cls = bill.classification;
    final isDirect = bill.seriesName.toLowerCase().contains('direct') || bill.badgeText.contains('DIRECT');
    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;
    final isMobile = screenWidth < 600;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Container(
        width: screenWidth > 850 ? 800 : screenWidth * 0.95,
        height: screenHeight > 750 ? 680 : screenHeight * 0.92,
        padding: EdgeInsets.all(isMobile ? 12 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Modal Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.receipt_long_rounded, color: Color(0xFF0F766E), size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Text(
                            cls.isChallan
                                ? (isDirect ? 'Direct Delivery Challan' : 'Delivery Challan')
                                : cls.displayTitle,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          Text(
                            '#${bill.voucherNo}',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF0F766E)),
                          ),
                          if (cls.isChallan) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: bill.isChallanPending ? Colors.amber.shade50 : Colors.green.shade50,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: bill.isChallanPending ? Colors.amber.shade300 : Colors.green.shade300),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    bill.isChallanPending ? Icons.hourglass_top_rounded : Icons.check_circle_outline,
                                    size: 12,
                                    color: bill.isChallanPending ? const Color(0xFFB45309) : const Color(0xFF15803D),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    bill.isChallanPending
                                        ? 'PENDING FOR BILL MAKING'
                                        : 'BILLED (Invoice #${bill.billedInvoiceNo})',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: bill.isChallanPending ? const Color(0xFFB45309) : const Color(0xFF15803D),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      Text(
                        'Date: ${dateFormat.format(bill.date)} • Series: ${bill.seriesName}',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // 2. Full Party Information Card (Address, GSTIN, State, Phone)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppThemeService().inputFillColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppThemeService().borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.business_rounded, size: 16, color: Color(0xFF0F766E)),
                      const SizedBox(width: 6),
                      Text(
                        bill.partyName,
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppThemeService().primaryTextColor),
                      ),
                    ],
                  ),
                  if (bill.partyAddress.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      bill.partyAddress,
                      style: TextStyle(fontSize: 11, color: AppThemeService().secondaryTextColor),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (bill.partyGstin.isNotEmpty)
                        Text(
                          'GSTIN: ${bill.partyGstin}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0F766E)),
                        ),
                      if (bill.partyState.isNotEmpty)
                        Text(
                          'State: ${bill.partyState}',
                          style: TextStyle(fontSize: 11, color: AppThemeService().secondaryTextColor),
                        ),
                      if (bill.partyPhone.isNotEmpty)
                        Text(
                          'Phone: ${bill.partyPhone}',
                          style: TextStyle(fontSize: 11, color: AppThemeService().secondaryTextColor),
                        ),
                      if (bill.refChallanNos.isNotEmpty && bill.refChallanNos != bill.voucherNo)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Ref Challans: ${bill.refChallanNos}',
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.blue.shade800),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),

            // E-Invoice & E-Way Bill Information Card (When Present)
            if (bill.hasEInvoice || bill.hasEWayBill) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: AppThemeService().inputFillColor,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppThemeService().borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (bill.hasEInvoice) ...[
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F172A),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'E-INVOICE',
                              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'IRN: ${bill.eInvIrn}',
                              style: TextStyle(fontSize: 10.5, fontFamily: 'monospace', fontWeight: FontWeight.w600, color: AppThemeService().primaryTextColor),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.copy_rounded, size: 14, color: Color(0xFF2563EB)),
                            tooltip: 'Copy 64-char IRN',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: bill.eInvIrn));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('IRN copied to clipboard!'), duration: Duration(seconds: 2)),
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          if (bill.eInvAckNo.isNotEmpty)
                            Text('Ack No: ${bill.eInvAckNo}', style: TextStyle(fontSize: 11, color: AppThemeService().secondaryTextColor)),
                          if (bill.eInvAckDate.isNotEmpty)
                            Text('Ack Dt: ${bill.eInvAckDate}', style: TextStyle(fontSize: 11, color: AppThemeService().secondaryTextColor)),
                          if (bill.hasEWayBill)
                            Text('E-Way Bill: ${bill.eWayBillNo}${bill.eWayBillDate.isNotEmpty ? " (Dt: ${bill.eWayBillDate})" : ""}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0F766E))),
                        ],
                      ),
                    ] else if (bill.hasEWayBill) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F766E),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'E-WAY BILL',
                              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                          ),
                          Text('E-Way Bill No: ${bill.eWayBillNo}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppThemeService().primaryTextColor)),
                          if (bill.eWayBillDate.isNotEmpty)
                            Text('Date: ${bill.eWayBillDate}', style: TextStyle(fontSize: 11, color: AppThemeService().secondaryTextColor)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],

            // Transport & Dispatch Details Card (When Present)
            if (bill.hasTransportDetails) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: AppThemeService().inputFillColor,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppThemeService().borderColor),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.local_shipping_outlined, size: 16, color: Color(0xFF2563EB)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Wrap(
                        spacing: 14,
                        runSpacing: 4,
                        children: [
                          if (bill.transport.isNotEmpty)
                            Text.rich(
                              TextSpan(
                                text: 'Transporter: ',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppThemeService().secondaryTextColor),
                                children: [
                                  TextSpan(text: bill.transport, style: TextStyle(fontWeight: FontWeight.normal, color: AppThemeService().primaryTextColor)),
                                ],
                              ),
                            ),
                          if (bill.vehicleNo.isNotEmpty)
                            Text.rich(
                              TextSpan(
                                text: 'Vehicle: ',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppThemeService().secondaryTextColor),
                                children: [
                                  TextSpan(text: bill.vehicleNo, style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF0F766E))),
                                ],
                              ),
                            ),
                          if (bill.station.isNotEmpty)
                            Text.rich(
                              TextSpan(
                                text: 'Station: ',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppThemeService().secondaryTextColor),
                                children: [
                                  TextSpan(text: bill.station, style: TextStyle(fontWeight: FontWeight.normal, color: AppThemeService().primaryTextColor)),
                                ],
                              ),
                            ),
                          if (bill.grNo.isNotEmpty)
                            Text.rich(
                              TextSpan(
                                text: 'GR/LR: ',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppThemeService().secondaryTextColor),
                                children: [
                                  TextSpan(
                                    text: '${bill.grNo}${bill.grDate.isNotEmpty ? " (Dt: ${bill.grDate})" : ""}',
                                    style: TextStyle(fontWeight: FontWeight.normal, color: AppThemeService().primaryTextColor),
                                  ),
                                ],
                              ),
                            ),
                          if (bill.distance > 0)
                            Text(
                              'Distance: ${bill.distance.toStringAsFixed(0)} KM',
                              style: TextStyle(fontSize: 11, color: AppThemeService().secondaryTextColor),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),

            // 3. Items Table Header & List
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: AppThemeService().borderColor),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    // Column header
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppThemeService().inputFillColor,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
                      ),
                      child: const Row(
                        children: [
                          SizedBox(width: 30, child: Text('#', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          Expanded(flex: 5, child: Text('Item Description', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          Expanded(flex: 2, child: Text('Qty', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          Expanded(flex: 2, child: Text('Rate', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          Expanded(flex: 3, child: Text('Amount', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.separated(
                        itemCount: bill.items.length,
                        separatorBuilder: (ctx, i) => const Divider(height: 1),
                        itemBuilder: (ctx, i) {
                          final item = bill.items[i];
                          final isItemMatched = selectedItemName != null &&
                              item.itemName.toLowerCase().contains(selectedItemName!.toLowerCase());

                          return Container(
                            color: isItemMatched ? const Color(0xFF0F766E).withValues(alpha: 0.08) : Colors.transparent,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 30,
                                  child: Text('${item.sNo}.', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.grey)),
                                ),
                                Expanded(
                                  flex: 5,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              item.itemName,
                                              style: TextStyle(
                                                fontWeight: isItemMatched ? FontWeight.bold : FontWeight.w600,
                                                fontSize: 12.5,
                                                color: isItemMatched ? const Color(0xFF0F766E) : AppThemeService().primaryTextColor,
                                              ),
                                            ),
                                          ),
                                          if (isItemMatched)
                                            Container(
                                              margin: const EdgeInsets.only(left: 6),
                                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF0F766E),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: const Text(
                                                'FILTER MATCH',
                                                style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: Colors.white),
                                              ),
                                            ),
                                        ],
                                      ),
                                      if (item.hsnCode.isNotEmpty)
                                        Text('HSN / SAC: ${item.hsnCode}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF0F766E))),
                                      if (item.hasDescription)
                                        Container(
                                          margin: const EdgeInsets.only(top: 3),
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFFFBEB),
                                            borderRadius: BorderRadius.circular(4),
                                            border: Border.all(color: const Color(0xFFFDE68A), width: 0.6),
                                          ),
                                          child: Text(
                                            item.description.trim(),
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              fontStyle: FontStyle.italic,
                                              color: Color(0xFF92400E),
                                              height: 1.25,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    '${item.qty % 1 == 0 ? item.qty.toInt() : item.qty} ${item.unit}',
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    'Rs. ${currency.format(item.rate)}',
                                    textAlign: TextAlign.right,
                                    style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Text(
                                    'Rs. ${currency.format(item.amount)}',
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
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
            ),
            const SizedBox(height: 10),

            // 4. GST Breakdown & Grand Total Summary Box
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  // Amount in words & items count
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${bill.itemCount} item(s) • Total Qty: ${bill.totalQty % 1 == 0 ? bill.totalQty.toInt() : bill.totalQty}',
                          style: const TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          PartyBillPdfService.numberToWords(bill.totalAmount),
                          style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),

                  // GST Breakdown & Grand Total
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (bill.hasSundries) ...[
                          if (bill.hasDiscount || bill.hasCharges)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Items Subtotal:', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                                Text('Rs. ${currency.format(bill.subtotal)}', style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
                              ],
                            ),
                          for (final s in bill.billSundries)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${s.name}${s.rate > 0 ? " (${s.rate.toStringAsFixed(s.rate % 1 == 0 ? 0 : 2)}%)" : ""}:',
                                  style: TextStyle(
                                    color: s.isDiscount ? const Color(0xFFFDE68A) : const Color(0xFF93C5FD),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                Text(
                                  '${s.isDiscount ? "(-) " : "(+) "}Rs. ${currency.format(s.amount.abs())}',
                                  style: TextStyle(
                                    color: s.isDiscount ? const Color(0xFFFDE68A) : const Color(0xFF93C5FD),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          const Divider(height: 6, thickness: 0.5, color: Colors.white24),
                        ],
                        if (bill.hasGst) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Taxable Amount:', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                              Text('Rs. ${currency.format(bill.taxableAmount > 0 ? bill.taxableAmount : bill.subtotal)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 10.5)),
                            ],
                          ),
                          if (bill.cgstAmount > 0)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('CGST (Central Tax):', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                                Text('Rs. ${currency.format(bill.cgstAmount)}', style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
                              ],
                            ),
                          if (bill.sgstAmount > 0)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('SGST (State Tax):', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                                Text('Rs. ${currency.format(bill.sgstAmount)}', style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
                              ],
                            ),
                          if (bill.igstAmount > 0)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('IGST (Integrated Tax):', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                                Text('Rs. ${currency.format(bill.igstAmount)}', style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
                              ],
                            ),
                          if (bill.roundOff != 0)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Round Off:', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                                Text('Rs. ${currency.format(bill.roundOff)}', style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
                              ],
                            ),
                          const Divider(height: 8, thickness: 0.5, color: Colors.white24),
                        ],
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              cls.isChallan ? 'Total Estimated Value:' : 'Grand Total:',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            Text(
                              'Rs. ${currency.format(bill.totalAmount)}',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 5. Action Buttons: WhatsApp, View PDF, Print Bill (Scrollable on mobile)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  // 1. Send via WhatsApp
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => PartyBillPdfService.sendBillViaWhatsApp(bill),
                    icon: const Icon(Icons.share, size: 15),
                    label: const Text('WhatsApp', style: TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 8),

                  // 2. View PDF (In-App PDF Viewer Modal)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: onViewPdf,
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                    label: const Text('View PDF', style: TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 8),

                  // 3. Print Bill
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => PartyBillPdfService.printBill(bill),
                    icon: const Icon(Icons.print_outlined, size: 15),
                    label: const Text('Print Bill', style: TextStyle(fontSize: 12)),
                  ),

                  const SizedBox(width: 16),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
