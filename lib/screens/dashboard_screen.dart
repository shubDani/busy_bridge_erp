import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/supabase_service.dart';
import '../services/excel_service.dart';
import '../services/stock_intelligence_service.dart';
import '../services/app_theme_service.dart';
import '../services/app_settings_service.dart';
import '../widgets/apple_glass_card.dart';
import '../utils/utils.dart';
import 'inventory/packaging_links_dialog.dart';

class DashboardScreen extends StatefulWidget {
  final Function(int) onNavigate;
  const DashboardScreen({super.key, required this.onNavigate});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  String _activeCategory = 'all'; // 'all', 'core', 'ai'
  final TextEditingController _searchCtrl = TextEditingController();

  int? _cachedItemsLength;
  int? _cachedItemsHash;
  int _cachedTotalItems = 0;
  double _cachedTotalUnits = 0.0;
  int _cachedInStockItems = 0;
  int _cachedDeficitCount = 0;
  int _cachedBoxLinkedCount = 0;
  int _cachedGroupsCount = 0;

  int? _cachedRadarItemsLength;
  int? _cachedRadarLogsLength;
  StockRequirementSummary? _cachedRadarSummary;
  Stream<List<ItemModel>>? _itemsStream;
  Stream<List<ItemModel>> get _effectiveItemsStream =>
      _itemsStream ??= SupabaseService().itemsStream;

  @override
  void initState() {
    super.initState();
    _itemsStream = SupabaseService().itemsStream;
    AppThemeService().modeNotifier.addListener(_onThemeChanged);
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AppThemeService().modeNotifier.removeListener(_onThemeChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = ResponsiveLayout.isMobile(context);
    final isTablet = ResponsiveLayout.isTablet(context);

    final double screenPadding = ResponsiveLayout.value(
      context,
      mobile: 14.0,
      tablet: 22.0,
      desktop: 36.0,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: StreamBuilder<List<ItemModel>>(
          stream: _effectiveItemsStream,
          builder: (context, snapshot) {
            final items = snapshot.data ?? [];
            final itemsHash = items.hashCode;
            if (_cachedItemsLength != items.length || _cachedItemsHash != itemsHash) {
              _cachedItemsLength = items.length;
              _cachedItemsHash = itemsHash;
              _cachedTotalItems = items.length;
              double units = 0.0;
              int inStock = 0;
              int deficit = 0;
              int boxLinked = 0;
              final groupsSet = <String>{};
              final parentBoxIds = <String>{};
              for (int i = 0; i < items.length; i++) {
                final it = items[i];
                units += it.stock;
                if (it.stock > 0) inStock++;
                if (it.stock < 0) deficit++;
                if (it.packagingParentId != null && it.packagingParentId!.isNotEmpty) {
                  parentBoxIds.add(it.packagingParentId!);
                }
                if (it.isPackagingChild) {
                  boxLinked++;
                }
                if (it.group.isNotEmpty) {
                  final trimmed = it.group.trim();
                  if (trimmed.isNotEmpty) groupsSet.add(trimmed);
                }
              }
              boxLinked += parentBoxIds.length;
              _cachedTotalUnits = units;
              _cachedInStockItems = inStock;
              _cachedDeficitCount = deficit;
              _cachedBoxLinkedCount = boxLinked;
              _cachedGroupsCount = groupsSet.length;
            }

            final totalItems = _cachedTotalItems;
            final totalUnits = _cachedTotalUnits;
            final inStockItems = _cachedInStockItems;
            final deficitCount = _cachedDeficitCount;
            final boxLinkedCount = _cachedBoxLinkedCount;
            final groupsCount = _cachedGroupsCount;

            return SingleChildScrollView(
              padding: EdgeInsets.all(screenPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ==========================================
                  // 1. BRAND HERO CARD WITH OFFICIAL LOGO
                  // ==========================================
                  _buildHeroCard(context, isMobile, totalItems),

                  const SizedBox(height: 24),

                  // ==========================================
                  // 2. LIVE METRICS OVERVIEW
                  // ==========================================
                  RepaintBoundary(
                    child: _buildMetricsGrid(
                      context: context,
                      isMobile: isMobile,
                      isTablet: isTablet,
                      totalItems: totalItems,
                      totalUnits: totalUnits,
                      inStockItems: inStockItems,
                      deficitCount: deficitCount,
                      boxLinkedCount: boxLinkedCount,
                      groupsCount: groupsCount,
                    ),
                  ),

                  const SizedBox(height: 20),

                  // ==========================================
                  // 2B. AI PROCUREMENT RADAR BANNER (Conditionally shown if AI radar enabled)
                  // ==========================================
                  AnimatedBuilder(
                    animation: Listenable.merge([
                      AppSettingsService().aiEnabledNotifier,
                      AppSettingsService().aiRadarEnabledNotifier,
                    ]),
                    builder: (context, _) {
                      if (!AppSettingsService().isAiRadarEnabled) {
                        return const SizedBox.shrink();
                      }
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildAiRadarBanner(context, items, isMobile),
                          const SizedBox(height: 28),
                        ],
                      );
                    },
                  ),

                  // ==========================================
                  // 2C. WORKSPACES HEADER & CATEGORY FILTER
                  // ==========================================
                  _buildWorkspaceFilterBar(isMobile),

                  const SizedBox(height: 16),

                  // ==========================================
                  // 3. RESPONSIVE MODULE CARDS
                  // ==========================================
                  RepaintBoundary(
                    child: _buildModulesGrid(context, isMobile, isTablet),
                  ),

                  const SizedBox(height: 32),

                  // ==========================================
                  // 4. QUICK SHORTCUTS STRIP
                  // ==========================================
                  _buildQuickActionStrip(context, isMobile),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeroCard(BuildContext context, bool isMobile, int totalItems) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isMobile ? 18.0 : 24.0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF1D1D1F), // Apple Dark Graphite
            Color(0xFF2C2C2E), // Apple Dark Secondary
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: const Color(0xFF38383A), width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                child: AppBrandLogo.horizontal(
                  size: isMobile ? 36 : 40,
                  isDark: true,
                  showSubtitle: true,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF34C759).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF34C759).withValues(alpha: 0.4), width: 0.8),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, color: Color(0xFF34C759), size: 8),
                    SizedBox(width: 6),
                    Text(
                      'LOCAL DB READY',
                      style: TextStyle(
                        color: Color(0xFF34D399),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Industrial Inventory & Barcode Automation ERP',
            style: TextStyle(
              color: const Color(0xFFF5F5F7),
              fontSize: isMobile ? 14 : 17,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Seamlessly manage pipes, valves, machinery hardware, import Busy Excel sheets, and print standard ST-21 labels.',
            style: TextStyle(
              color: const Color(0xFF8E8E93),
              fontSize: isMobile ? 12 : 13.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildHeroPill(
                icon: Icons.qr_code_scanner_rounded,
                label: 'Kiosk Scanner',
                onTap: () => widget.onNavigate(3),
              ),
              _buildHeroPill(
                icon: Icons.inventory_2_outlined,
                label: 'Packaging Rebalance',
                onTap: () => showDialog(
                  context: context,
                  builder: (_) => const PackagingLinksDialog(),
                ),
              ),
              _buildHeroPill(
                icon: Icons.auto_awesome,
                label: 'AI Intelligence Hub',
                onTap: () => widget.onNavigate(4),
              ),
              _buildHeroPill(
                icon: Icons.account_balance_wallet_rounded,
                label: 'Party Ledger',
                onTap: () => widget.onNavigate(5),
              ),
              _buildHeroPill(
                icon: Icons.settings_rounded,
                label: 'Settings',
                onTap: () => widget.onNavigate(6),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroPill({required IconData icon, required String label, required VoidCallback onTap}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withValues(alpha: 0.18), width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 14),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: -0.2),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetricsGrid({
    required BuildContext context,
    required bool isMobile,
    required bool isTablet,
    required int totalItems,
    required double totalUnits,
    required int inStockItems,
    required int deficitCount,
    required int boxLinkedCount,
    required int groupsCount,
  }) {
    final metrics = [
      _MetricData(
        title: 'Catalog Items',
        value: totalItems.toString(),
        unit: 'Products',
        icon: Icons.inventory_2_rounded,
        accent: const Color(0xFF0F172A),
        onTap: () => widget.onNavigate(1),
      ),
      _MetricData(
        title: 'In-Stock SKUs',
        value: inStockItems.toString(),
        unit: '$totalItems Active',
        icon: Icons.check_circle_outline_rounded,
        accent: const Color(0xFF059669),
        onTap: () => widget.onNavigate(1),
      ),
      _MetricData(
        title: 'Total Stock',
        value: UnitHelper.formatQty(totalUnits),
        unit: 'Units',
        icon: Icons.warehouse_rounded,
        accent: const Color(0xFF2563EB),
        onTap: () => widget.onNavigate(1),
      ),
      _MetricData(
        title: 'Deficit Stock (< 0)',
        value: deficitCount.toString(),
        unit: deficitCount > 0 ? '⚠️ ACTION NEEDED' : 'BALANCED',
        icon: Icons.warning_amber_rounded,
        accent: deficitCount > 0 ? const Color(0xFFDC2626) : const Color(0xFF64748B),
        isAlert: deficitCount > 0,
        onTap: () => showDialog(
          context: context,
          builder: (_) => const PackagingLinksDialog(initialTabIndex: 2),
        ),
      ),
      _MetricData(
        title: 'Packaging Links',
        value: boxLinkedCount.toString(),
        unit: boxLinkedCount > 0 ? 'Box Pairs' : 'None Linked',
        icon: Icons.inventory_2_outlined,
        accent: const Color(0xFF0D9488),
        onTap: () => showDialog(
          context: context,
          builder: (_) => const PackagingLinksDialog(),
        ),
      ),
      _MetricData(
        title: 'Product Groups',
        value: groupsCount.toString(),
        unit: 'Categories',
        icon: Icons.category_rounded,
        accent: const Color(0xFFD97706),
        onTap: () => widget.onNavigate(1),
      ),
    ];

    return LayoutBuilder(
      builder: (ctx, constraints) {
        int cols = 6;
        if (constraints.maxWidth < 650) {
          cols = 2;
        } else if (constraints.maxWidth < 1150) {
          cols = 3;
        }
        const spacing = 10.0;
        final cardWidth = (constraints.maxWidth - (cols - 1) * spacing) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: metrics
              .map((m) => SizedBox(width: cardWidth, child: _buildMetricCard(m, isMobile: isMobile)))
              .toList(),
        );
      },
    );
  }

  Widget _buildMetricCard(_MetricData data, {bool isMobile = false}) {
    return AppleGlassCard(
      onTap: data.onTap,
      isAlert: data.isAlert,
      borderRadius: BorderRadius.circular(14),
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 12 : 14,
        vertical: isMobile ? 12 : 14,
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: data.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(data.icon, color: data.accent, size: isMobile ? 18 : 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  data.title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppThemeService().secondaryTextColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: Text(
                        data.value,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isMobile ? 16 : 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: data.isAlert
                              ? const Color(0xFFFF3B30)
                              : AppThemeService().primaryTextColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        data.unit,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: data.isAlert
                              ? const Color(0xFFFF3B30)
                              : AppThemeService().secondaryTextColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkspaceFilterBar(bool isMobile) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.dashboard_customize_rounded, size: 18, color: AppThemeService().tabIndicatorColor),
                const SizedBox(width: 8),
                Text(
                  'WORKSPACES & TOOLS',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppThemeService().secondaryTextColor,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppThemeService().inputFillColor,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppThemeService().borderColor, width: 0.8),
                  ),
                  child: Text(
                    '9 Active Workspaces',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppThemeService().secondaryTextColor),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 620;

            final searchField = TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Quick find workspace (e.g. "Scanner", "Excel", "Ledger", "Packaging", "Reorder")...',
                hintStyle: TextStyle(fontSize: 12.5, color: AppThemeService().secondaryTextColor),
                prefixIcon: Icon(Icons.search_rounded, size: 20, color: AppThemeService().secondaryTextColor),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear, size: 18, color: AppThemeService().secondaryTextColor),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() {});
                        },
                      )
                    : null,
                isDense: true,
                filled: true,
                fillColor: AppThemeService().inputFillColor,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: AppThemeService().tabIndicatorColor, width: 1.2),
                ),
              ),
            );

            final filterChips = SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip('all', 'All Workspaces (9)', Icons.apps_rounded),
                  const SizedBox(width: 8),
                  _buildFilterChip('core', 'Warehouse Core (5)', Icons.inventory_2_rounded),
                  const SizedBox(width: 8),
                  _buildFilterChip('ai', 'AI & Automation (4)', Icons.auto_awesome),
                ],
              ),
            );

            if (isNarrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  searchField,
                  const SizedBox(height: 10),
                  filterChips,
                ],
              );
            }

            return Row(
              children: [
                Expanded(child: searchField),
                const SizedBox(width: 14),
                filterChips,
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildFilterChip(String key, String label, IconData icon) {
    final bool isSelected = _activeCategory == key;
    return ChoiceChip(
      selected: isSelected,
      onSelected: (_) => setState(() => _activeCategory = key),
      avatar: Icon(icon, size: 15, color: isSelected ? AppThemeService().tabSelectedTextColor : AppThemeService().secondaryTextColor),
      label: Text(label),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
        color: isSelected ? AppThemeService().tabSelectedTextColor : AppThemeService().primaryTextColor,
        letterSpacing: -0.2,
      ),
      selectedColor: AppThemeService().tabSelectedColor,
      backgroundColor: AppThemeService().inputFillColor,
      side: BorderSide(
        color: isSelected ? AppThemeService().tabSelectedColor : AppThemeService().borderColor,
        width: 0.8,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    );
  }

  Widget _buildModulesGrid(BuildContext context, bool isMobile, bool isTablet) {
    final allModules = [
      _ModuleItem(
        title: 'Master Database',
        badge: 'EXCEL DRAG & DROP',
        subtitle: 'Bulk sync Busy Excel sheets, edit product specifications, and manage catalog.',
        icon: Icons.storage_rounded,
        color: const Color(0xFF2563EB), // Blue
        index: 1,
        category: 'core',
        shortcut: 'Alt+2',
      ),
      _ModuleItem(
        title: 'Packaging & Rebalance',
        badge: 'DEFICIT AUTO-RESOLVER',
        subtitle: 'Auto-detect deficit packets sold from master boxes, execute conversions, and audit journals.',
        icon: Icons.inventory_2_outlined,
        color: const Color(0xFF0D9488), // Teal
        index: -1,
        category: 'core',
        shortcut: 'Ctrl+P',
        customAction: () => showDialog(
          context: context,
          builder: (_) => const PackagingLinksDialog(),
        ),
      ),
      _ModuleItem(
        title: 'Label Maker Pro',
        badge: 'ST-21 BARCODES',
        subtitle: 'Design & print 63.5×38.1mm sheets, skip used labels, and print to laser/inkjet.',
        icon: Icons.print_rounded,
        color: const Color(0xFF059669), // Emerald
        index: 2,
        category: 'core',
        shortcut: 'Alt+3',
      ),
      _ModuleItem(
        title: 'Kiosk Scanner',
        badge: 'FAST DISPATCH',
        subtitle: 'Connect laser scanner or camera to update inventory counts with zero keyboard input.',
        icon: Icons.qr_code_scanner_rounded,
        color: const Color(0xFFD97706), // Amber
        index: 3,
        category: 'core',
        shortcut: 'Alt+4',
      ),
      _ModuleItem(
        title: 'Party Ledger & Statements',
        badge: 'BILLS, CHALLANS & ACCOUNT LEDGER',
        subtitle: 'Customer & supplier account ledger, bill line-items, GST invoice PDF generation & WhatsApp sharing.',
        icon: Icons.account_balance_wallet_rounded,
        color: const Color(0xFF0284C7), // Sky Blue
        index: 5,
        category: 'core',
        shortcut: 'Alt+6',
      ),
      _ModuleItem(
        title: 'AI Intelligence Hub',
        badge: 'COPILOT, REORDER, CLEANER & BILL SCANNER',
        subtitle: 'Unified AI suite: Ask My Warehouse Copilot, Automated Stock Reorder, Smart Catalog Cleaner & AI Bill Scanner.',
        icon: Icons.auto_awesome,
        color: const Color(0xFF7C3AED), // Purple
        index: 4,
        category: 'ai',
        shortcut: 'Alt+5',
      ),
      _ModuleItem(
        title: 'Settings & Security',
        badge: 'APPEARANCE, ADMIN PIN & ACCESS',
        subtitle: 'Customize 6 visual theme modes, dark mode, Admin PIN security, and AI low-power mode.',
        icon: Icons.settings_rounded,
        color: const Color(0xFF64748B), // Slate
        index: 6,
        category: 'core',
        shortcut: 'Alt+7',
      ),
    ];

    var displayedModules = allModules;
    if (_activeCategory == 'core') {
      displayedModules = displayedModules.where((m) => m.category == 'core').toList();
    } else if (_activeCategory == 'ai') {
      displayedModules = displayedModules.where((m) => m.category == 'ai').toList();
    }

    if (_searchCtrl.text.trim().isNotEmpty) {
      final q = _searchCtrl.text.trim().toLowerCase();
      displayedModules = displayedModules.where((m) {
        return m.title.toLowerCase().contains(q) ||
            m.subtitle.toLowerCase().contains(q) ||
            m.badge.toLowerCase().contains(q);
      }).toList();
    }

    if (displayedModules.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: AppThemeService().cardBackgroundColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppThemeService().borderColor),
        ),
        child: Column(
          children: [
            const Icon(Icons.search_off_rounded, size: 44, color: Color(0xFF94A3B8)),
            const SizedBox(height: 10),
            Text(
              'No workspaces matched "${_searchCtrl.text}"',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppThemeService().primaryTextColor),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () {
                _searchCtrl.clear();
                setState(() => _activeCategory = 'all');
              },
              child: const Text('Reset All Filters'),
            ),
          ],
        ),
      );
    }

    if (isMobile) {
      return Column(
        children: [
          for (int i = 0; i < displayedModules.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _buildModuleCard(context, displayedModules[i], isMobile),
          ],
        ],
      );
    }

    return LayoutBuilder(
      builder: (ctx, constraints) {
        final double cardWidth = (isTablet || constraints.maxWidth < 1180)
            ? (constraints.maxWidth - 16) / 2
            : (constraints.maxWidth - 2 * 16) / 3;
        return Wrap(
          spacing: 16,
          runSpacing: 16,
          children: displayedModules
              .map((m) => SizedBox(width: cardWidth, child: _buildModuleCard(context, m, isMobile)))
              .toList(),
        );
      },
    );
  }

  Widget _buildModuleCard(BuildContext context, _ModuleItem item, bool isMobile) {
    return AppleGlassCard(
      onTap: () {
        if (item.customAction != null) {
          item.customAction!();
        } else {
          widget.onNavigate(item.index);
        }
      },
      borderRadius: BorderRadius.circular(16),
      padding: EdgeInsets.all(isMobile ? 16.0 : 20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(item.icon, size: isMobile ? 24 : 28, color: item.color),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  item.badge,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: item.color,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            item.title,
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w600,
              color: AppThemeService().primaryTextColor,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.subtitle,
            style: TextStyle(
              fontSize: 12.5,
              color: AppThemeService().secondaryTextColor,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Text(
                    'OPEN WORKSPACE',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      color: item.color,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.arrow_forward_rounded, size: 14, color: item.color),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppThemeService().inputFillColor,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppThemeService().borderColor, width: 0.8),
                ),
                child: Text(
                  item.shortcut,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: AppThemeService().secondaryTextColor,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionStrip(BuildContext context, bool isMobile) {
    return Container(
      padding: EdgeInsets.all(isMobile ? 14 : 18),
      decoration: BoxDecoration(
        color: AppThemeService().cardBackgroundColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppThemeService().borderColor, width: 0.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: AppThemeService().isDark ? 0.25 : 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.bolt_rounded, color: Color(0xFFFF9500), size: 20),
              const SizedBox(width: 8),
              Text(
                'Quick Shortcuts:',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: AppThemeService().primaryTextColor, letterSpacing: -0.2),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppThemeService().inputFillColor,
                  foregroundColor: AppThemeService().primaryTextColor,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  side: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.file_upload_outlined, size: 16),
                label: const Text('Import Busy Excel'),
                onPressed: () => ExcelService.importBusyExcel(context: context, dbService: SupabaseService()),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppThemeService().inputFillColor,
                  foregroundColor: const Color(0xFF0D9488),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  side: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.inventory_2_outlined, size: 16),
                label: const Text('Packaging Rebalance'),
                onPressed: () => showDialog(
                  context: context,
                  builder: (_) => const PackagingLinksDialog(),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppThemeService().inputFillColor,
                  foregroundColor: const Color(0xFF34C759),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  side: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.print_outlined, size: 16),
                label: const Text('ST-21 Label Maker'),
                onPressed: () => widget.onNavigate(2),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppThemeService().inputFillColor,
                  foregroundColor: const Color(0xFF007AFF),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  side: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.qr_code_scanner, size: 16),
                label: const Text('Open Kiosk Scanner'),
                onPressed: () => widget.onNavigate(3),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppThemeService().inputFillColor,
                  foregroundColor: const Color(0xFF5856D6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  side: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.auto_awesome, size: 16),
                label: const Text('AI Intelligence Hub'),
                onPressed: () => widget.onNavigate(4),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppThemeService().inputFillColor,
                  foregroundColor: const Color(0xFF007AFF),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  side: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.account_balance_wallet_rounded, size: 16),
                label: const Text('Party Ledger'),
                onPressed: () => widget.onNavigate(5),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppThemeService().inputFillColor,
                  foregroundColor: const Color(0xFF64748B),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  side: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.settings_suggest_rounded, size: 16),
                label: const Text('Settings'),
                onPressed: () => widget.onNavigate(6),
              ),
            ],
          )
        ],
      ),
    );
  }

  Widget _buildAiRadarBanner(BuildContext context, List<ItemModel> items, bool isMobile) {
    final logs = SupabaseService().allLogs;
    if (_cachedRadarSummary == null ||
        _cachedRadarItemsLength != items.length ||
        _cachedRadarLogsLength != logs.length) {
      _cachedRadarItemsLength = items.length;
      _cachedRadarLogsLength = logs.length;
      _cachedRadarSummary = StockIntelligenceService.analyze(items: items, logs: logs);
    }
    final summary = _cachedRadarSummary!;
    final hasAlerts = summary.totalAtRiskCount > 0;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: isMobile ? 14.0 : 20.0, vertical: isMobile ? 14.0 : 16.0),
      decoration: BoxDecoration(
        color: hasAlerts
            ? (AppThemeService().isDark ? const Color(0xFF2C2208) : const Color(0xFFFFFBEB))
            : (AppThemeService().isDark ? const Color(0xFF0C2417) : const Color(0xFFF0FDF4)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hasAlerts ? const Color(0xFFFF9500).withValues(alpha: 0.4) : const Color(0xFF34C759).withValues(alpha: 0.4),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: isMobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: hasAlerts ? const Color(0xFFFF9500).withValues(alpha: 0.15) : const Color(0xFF34C759).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        hasAlerts ? Icons.auto_awesome : Icons.check_circle_outline,
                        color: hasAlerts ? const Color(0xFFFF9500) : const Color(0xFF34C759),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'AI PROCUREMENT RADAR',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                          color: hasAlerts ? const Color(0xFFFF9500) : const Color(0xFF34C759),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  hasAlerts
                      ? '${summary.outOfStockCount} Out of Stock • ${summary.criticalCount} Critical (<7d) • ${summary.lowStockCount} Low Stock'
                      : 'All inventory levels healthy. No urgent reorders required.',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppThemeService().primaryTextColor, letterSpacing: -0.2),
                ),
                if (hasAlerts) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFF9500),
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                      label: Text('Open Reorder List (${summary.totalAtRiskCount})'),
                      onPressed: () => widget.onNavigate(4),
                    ),
                  ),
                ],
              ],
            )
          : Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: hasAlerts ? const Color(0xFFFF9500).withValues(alpha: 0.15) : const Color(0xFF34C759).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    hasAlerts ? Icons.auto_awesome : Icons.check_circle_outline,
                    color: hasAlerts ? const Color(0xFFFF9500) : const Color(0xFF34C759),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'AI PROCUREMENT RADAR',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                              color: hasAlerts ? const Color(0xFFFF9500) : const Color(0xFF34C759),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: hasAlerts ? const Color(0xFFFF3B30).withValues(alpha: 0.12) : const Color(0xFF34C759).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              hasAlerts ? '${summary.totalAtRiskCount} SKUs NEED ATTENTION' : 'STOCK HEALTHY',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: hasAlerts ? const Color(0xFFFF3B30) : const Color(0xFF34C759),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        hasAlerts
                            ? '${summary.outOfStockCount} Out of Stock items, ${summary.criticalCount} Critical (<7 days of stock), ${summary.lowStockCount} Low stock SKUs.'
                            : 'All catalog items currently satisfy safety thresholds. Zero stockouts detected.',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppThemeService().primaryTextColor, letterSpacing: -0.2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: hasAlerts ? const Color(0xFFFF9500) : const Color(0xFF34C759),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                  label: Text(hasAlerts ? 'Review Reorder List (${summary.totalAtRiskCount})' : 'View Procurement Hub'),
                  onPressed: () => widget.onNavigate(4),
                ),
              ],
            ),
    );
  }
}

class _MetricData {
  final String title;
  final String value;
  final String unit;
  final IconData icon;
  final Color accent;
  final bool isAlert;
  final VoidCallback? onTap;

  _MetricData({
    required this.title,
    required this.value,
    required this.unit,
    required this.icon,
    required this.accent,
    this.isAlert = false,
    this.onTap,
  });
}

class _ModuleItem {
  final String title;
  final String badge;
  final String subtitle;
  final IconData icon;
  final Color color;
  final int index;
  final String category; // 'core' or 'ai'
  final String shortcut;
  final VoidCallback? customAction;

  _ModuleItem({
    required this.title,
    required this.badge,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.index,
    required this.category,
    required this.shortcut,
    this.customAction,
  });
}