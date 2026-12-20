import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../utils/responsive_layout.dart';
import '../widgets/app_logo.dart';
import 'dashboard_screen.dart';
import 'inventory/item_database_screen.dart';
import 'labels/label_maker_screen.dart';
import 'scanner/kiosk_scanner_screen.dart';
import 'ai_assistant/ai_hub_screen.dart';
import 'party_ledger/party_ledger_screen.dart';
import '../services/supabase_service.dart';
import 'inventory/busy_sync_activity_panel.dart';
import '../services/busy_sql_sync_service.dart';
import '../services/auth_security_service.dart';
import '../services/app_theme_service.dart';
import '../services/app_update_service.dart';
import 'settings/settings_screen.dart';

class _ModuleMeta {
  final int index;
  final String title;
  final String shortTitle;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String category; // 'Core Operations' or 'AI & Automation'
  final String shortcut;

  const _ModuleMeta({
    required this.index,
    required this.title,
    required this.shortTitle,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.category,
    required this.shortcut,
  });
}

const List<_ModuleMeta> _allModules = [
  _ModuleMeta(
    index: 0,
    title: 'Dashboard Overview',
    shortTitle: 'Dashboard',
    subtitle: 'System metrics & workspace launchpad',
    icon: Icons.dashboard_rounded,
    color: Color(0xFF2563EB),
    category: 'Core Operations',
    shortcut: 'Alt+1',
  ),
  _ModuleMeta(
    index: 1,
    title: 'Master Database',
    shortTitle: 'Database',
    subtitle: 'Catalog items, inventory sync & busy excel',
    icon: Icons.inventory_2_rounded,
    color: Color(0xFF5856D6),
    category: 'Core Operations',
    shortcut: 'Alt+2',
  ),
  _ModuleMeta(
    index: 2,
    title: 'Label Maker Pro',
    shortTitle: 'Labels',
    subtitle: 'All A4 sticker sheets, thermal rolls, POS printers & slot skips',
    icon: Icons.print_rounded,
    color: Color(0xFF059669),
    category: 'Core Operations',
    shortcut: 'Alt+3',
  ),
  _ModuleMeta(
    index: 3,
    title: 'Kiosk Scanner',
    shortTitle: 'Scanner',
    subtitle: 'High-speed barcode scanner & physical check',
    icon: Icons.qr_code_scanner_rounded,
    color: Color(0xFF2563EB),
    category: 'Core Operations',
    shortcut: 'Alt+4',
  ),
  _ModuleMeta(
    index: 4,
    title: 'AI Intelligence Hub',
    shortTitle: 'AI Hub',
    subtitle: 'Copilot, Reorder, Cleaner & Bill Scanner',
    icon: Icons.auto_awesome,
    color: Color(0xFF7C3AED),
    category: 'AI & Automation',
    shortcut: 'Alt+5',
  ),
  _ModuleMeta(
    index: 5,
    title: 'Party Accounts & Ledger',
    shortTitle: 'Ledger',
    subtitle: 'Invoices, Returns, Delivery Challans & BUSY Account Ledger',
    icon: Icons.account_balance_wallet_rounded,
    color: Color(0xFF0284C7),
    category: 'Core Operations',
    shortcut: 'Alt+6',
  ),
  _ModuleMeta(
    index: 6,
    title: 'Settings & Security',
    shortTitle: 'Settings',
    subtitle: 'Admin PIN, Role Access, AI & System Updates',
    icon: Icons.settings_rounded,
    color: Color(0xFF64748B),
    category: 'System & Preferences',
    shortcut: 'Alt+7',
  ),
];

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _selectedIndex = 0;
  int _aiSubTab = 0;
  bool _busyActivitySelected = false;
  bool _sidebarCollapsed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AuthSecurityService().roleNotifier.addListener(_onRoleChanged);
    AppThemeService().modeNotifier.addListener(_onThemeChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppUpdateService().checkOnStartup(context);
    });
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  void _onRoleChanged() {
    if (mounted) {
      if (_selectedIndex == 5 && !AuthSecurityService().canAccessLedger) {
        setState(() {
          _selectedIndex = 0;
        });
      } else {
        setState(() {});
      }
    }
  }

  @override
  void dispose() {
    AuthSecurityService().roleNotifier.removeListener(_onRoleChanged);
    AppThemeService().modeNotifier.removeListener(_onThemeChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      debugPrint("📱 App resumed: Triggering automatic cloud sync...");
      SupabaseService().syncWithCloud();
    }
  }

  // Track visited screen indices so screens build on demand without freezing stale widgets across hot reload.
  final Set<int> _visitedIndices = {0};

  @override
  void reassemble() {
    super.reassemble();
    // Invalidate cached visited states on hot reload so screens always reflect the latest code & index mappings.
    _visitedIndices.clear();
    _visitedIndices.add(_selectedIndex);
  }

  Widget _buildLazyScreen(int index) {
    if (index == _selectedIndex || _visitedIndices.contains(index)) {
      _visitedIndices.add(index);
      final themeKey = AppThemeService().currentMode.name;
      switch (index) {
        case 0:
          return DashboardScreen(
            key: ValueKey('screen_dashboard_$themeKey'),
            onNavigate: _navigate,
          );
        case 1:
          return ItemDatabaseScreen(
            key: ValueKey('screen_database_$themeKey'),
            onNavigate: _navigate,
          );
        case 2:
          return LabelMakerScreen(
            key: ValueKey('screen_labels_$themeKey'),
            onNavigate: _navigate,
          );
        case 3:
          return KioskScannerScreen(
            key: ValueKey('screen_scanner_$themeKey'),
            onNavigate: _navigate,
          );
        case 4:
          return AiHubScreen(
            key: ValueKey('screen_ai_hub_${_aiSubTab}_$themeKey'),
            initialSubTab: _aiSubTab,
            onNavigate: _navigate,
          );
        case 5:
          if (!AuthSecurityService().canAccessLedger) {
            return _buildAccessDeniedScreen('Party Accounts & Ledger');
          }
          return PartyLedgerScreen(
            key: ValueKey('screen_party_ledger_$themeKey'),
          );
        case 6:
          return SettingsScreen(
            key: ValueKey('screen_settings_$themeKey'),
            onNavigate: _navigate,
          );
        default:
          return DashboardScreen(
            key: ValueKey('screen_dashboard_fallback_$themeKey'),
            onNavigate: _navigate,
          );
      }
    }
    return const SizedBox.shrink();
  }

  List<Widget> _getLazyIndexedScreens() {
    return List.generate(
      _allModules.length,
      (i) => _buildLazyScreen(i),
    );
  }

  void _navigate(int index, {int? aiSubTab}) {
    int targetIndex = index;

    // Remap legacy navigation indices for backward compatibility:
    if (aiSubTab != null) {
      targetIndex = 4; // AI Hub subtab target
      _aiSubTab = aiSubTab;
    } else if (index == 7) {
      // Legacy index 7 was Settings -> maps to index 6
      targetIndex = 6;
    } else if (index == 8) {
      // Legacy index 8 was Party Ledger -> maps to index 5
      targetIndex = 5;
    }

    if (targetIndex >= 0 && targetIndex < _allModules.length) {
      if (targetIndex == 5 && !AuthSecurityService().canAccessLedger) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('🔒 Party Accounts & Ledger is restricted to Admin only. Enter Admin PIN to unlock.'),
          ),
        );
        AuthSecurityService().showRoleSwitcherDialog(context);
        return;
      }
      setState(() {
        _selectedIndex = targetIndex;
        _busyActivitySelected = false;
      });
    }
  }

  int get _mobileNavIndex {
    if (_busyActivitySelected) return 4;
    final canLedger = AuthSecurityService().canAccessLedger;
    switch (_selectedIndex) {
      case 0:
        return 0; // Dashboard
      case 1:
        return 1; // Database
      case 5:
        return canLedger ? 2 : 4; // Party Ledger
      case 2:
        return canLedger ? 4 : 2; // Labels
      case 3:
        return 3; // Barcode Scanner
      default:
        return 4; // Modules
    }
  }

  Widget _buildBusyActivityContent() {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _busyActivitySelected = false),
            child: Container(
              color: Colors.black.withValues(alpha: 0.35),
            ),
          ),
        ),
        Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: BusySyncActivityPanel(
              expanded: true,
              onClose: () => setState(() => _busyActivitySelected = false),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBusyActivityBottomTab() {
    return SafeArea(
      top: false,
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: AppThemeService().sidebarBackgroundColor,
          border: Border(top: BorderSide(color: AppThemeService().borderColor, width: 0.8)),
        ),
        child: Row(
            children: [
              ValueListenableBuilder<List<BusySyncActivity>>(
                valueListenable: BusySqlSyncService().activityNotifier,
                builder: (context, activities, _) => InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => setState(
                    () => _busyActivitySelected = !_busyActivitySelected,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: _busyActivitySelected
                          ? AppThemeService().tabSelectedSoftColor
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Badge(
                          isLabelVisible: activities.isNotEmpty,
                          backgroundColor: AppThemeService().tabIndicatorColor,
                          smallSize: 6,
                          label: activities.isNotEmpty
                              ? Text(
                                  activities.length > 99 ? '99+' : '${activities.length}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 8.5),
                                )
                              : null,
                          child: Icon(
                            Icons.history_rounded,
                            color: _busyActivitySelected
                                ? AppThemeService().tabIndicatorColor
                                : const Color(0xFF8E8E93),
                            size: 14,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'BUSY Activity',
                          style: TextStyle(
                            color: _busyActivitySelected
                                ? AppThemeService().tabIndicatorColor
                                : AppThemeService().primaryTextColor,
                            fontWeight: _busyActivitySelected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            fontSize: 11,
                            letterSpacing: -0.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const Spacer(),
              ValueListenableBuilder<BusySyncResult?>(
                valueListenable: BusySqlSyncService().lastSyncResultNotifier,
                builder: (context, result, _) {
                  final isOk = result?.success ?? true;
                  final dotColor = isOk ? const Color(0xFF10B981) : const Color(0xFFEF4444);
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: dotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        isOk ? 'BUSY Sync Ready' : 'Sync Attention',
                        style: TextStyle(
                          color: AppThemeService().secondaryTextColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      );
  }

  void _showMobileMenuSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppThemeService().cardBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 5,
                      decoration: BoxDecoration(
                        color: AppThemeService().secondaryTextColor.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'All Workspaces & Modules',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppThemeService().primaryTextColor,
                          letterSpacing: -0.4,
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close, size: 20, color: AppThemeService().secondaryTextColor),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  Divider(color: AppThemeService().borderColor, height: 16),
                  const SizedBox(height: 4),

                  // Mobile Session Role Card (Allows 1-tap Admin / Warehouse Staff switching on Mobile!)
                  ValueListenableBuilder<UserRole>(
                    valueListenable: AuthSecurityService().roleNotifier,
                    builder: (context, role, _) {
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: role.color.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: role.color.withValues(alpha: 0.25)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: role.color.withValues(alpha: 0.16),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(role.icon, color: role.color, size: 20),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        role.displayName,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13.5,
                                          color: role.color,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: role.color.withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          role == UserRole.admin ? 'FULL' : 'STAFF',
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                            color: role.color,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    role == UserRole.admin
                                        ? 'Full administrative rights active.'
                                        : 'Kiosk & stock view only. Prices hidden.',
                                    style: const TextStyle(fontSize: 10.5, color: Color(0xFF8E8E93)),
                                  ),
                                ],
                              ),
                            ),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: role.color,
                                side: BorderSide(color: role.color.withValues(alpha: 0.4)),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () {
                                Navigator.pop(ctx);
                                AuthSecurityService().showRoleSwitcherDialog(context);
                              },
                              child: Text(
                                role == UserRole.admin ? 'Lock Staff' : 'Switch Admin',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  _buildCategorySection(ctx, 'Core Operations'),
                  const SizedBox(height: 12),
                  _buildCategorySection(ctx, 'AI & Automation'),
                  const SizedBox(height: 12),
                  _buildCategorySection(ctx, 'System & Preferences'),
                  const SizedBox(height: 12),
                  _buildBusyLogSection(ctx),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBusyLogSection(BuildContext ctx) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Text(
            'SYSTEM & DIAGNOSTICS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppThemeService().secondaryTextColor,
              letterSpacing: 1.0,
            ),
          ),
        ),
        ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 2,
          ),
          leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _busyActivitySelected
                  ? AppThemeService().tabSelectedColor
                  : AppThemeService().tabSelectedSoftColor,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.history_rounded,
              color: _busyActivitySelected
                  ? AppThemeService().tabSelectedTextColor
                  : AppThemeService().tabIndicatorColor,
              size: 20,
            ),
          ),
          title: Text(
            'BUSY Sync Logs & Activity',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              color: AppThemeService().primaryTextColor,
            ),
          ),
          subtitle: Text(
            'Live SQL sync status, records synced and error logs',
            style: TextStyle(fontSize: 11, color: AppThemeService().secondaryTextColor),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: ValueListenableBuilder<List<BusySyncActivity>>(
            valueListenable: BusySqlSyncService().activityNotifier,
            builder: (context, activities, _) => activities.isNotEmpty
                ? Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppThemeService().tabIndicatorColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      activities.length > 99 ? '99+' : '${activities.length}',
                      style: const TextStyle(
                        fontSize: 10,
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          onTap: () {
            Navigator.pop(ctx);
            setState(() => _busyActivitySelected = true);
          },
        ),
      ],
    );
  }

  Widget _buildCategorySection(BuildContext ctx, String category) {
    final modules = _allModules.where((m) {
      if (m.shortTitle == 'Ledger' && !AuthSecurityService().canAccessLedger) return false;
      return m.category == category;
    }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Text(
            category.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppThemeService().secondaryTextColor,
              letterSpacing: 1.0,
            ),
          ),
        ),
        ...modules.map((m) {
          final isSelected = _selectedIndex == m.index;
          return ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 2,
            ),
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isSelected ? m.color : m.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                m.icon,
                color: isSelected ? Colors.white : m.color,
                size: 20,
              ),
            ),
            title: Text(
              m.title,
              style: TextStyle(
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                color: isSelected ? AppThemeService().tabIndicatorColor : AppThemeService().primaryTextColor,
                fontSize: 14,
                letterSpacing: -0.2,
              ),
            ),
            subtitle: Text(
              m.subtitle,
              style: TextStyle(fontSize: 11, color: AppThemeService().secondaryTextColor),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: isSelected
                ? Icon(Icons.check_circle_rounded, color: AppThemeService().tabIndicatorColor, size: 20)
                : Text(
                    m.shortcut,
                    style: TextStyle(
                      fontSize: 10,
                      color: AppThemeService().secondaryTextColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
            onTap: () {
              Navigator.pop(ctx);
              _navigate(m.index);
            },
          );
        }),
      ],
    );
  }

  void _showQuickModuleSwitcher(BuildContext context) {
    showDialog(
      context: context,
      builder: (dialogCtx) {
        String query = '';
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final filtered = _allModules.where((m) {
              if (m.shortTitle == 'Ledger' && !AuthSecurityService().canAccessLedger) return false;
              if (query.isEmpty) return true;
              final q = query.toLowerCase();
              return m.title.toLowerCase().contains(q) ||
                  m.subtitle.toLowerCase().contains(q) ||
                  m.category.toLowerCase().contains(q) ||
                  m.shortcut.toLowerCase().contains(q);
            }).toList();

            return Dialog(
              backgroundColor: AppThemeService().cardBackgroundColor,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: AppThemeService().borderColor, width: 0.8),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 540,
                  maxHeight: 560,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.search,
                            color: AppThemeService().tabIndicatorColor,
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              autofocus: true,
                              decoration: InputDecoration(
                                hintText:
                                    'Jump to workspace or tool... (Alt+1..9)',
                                border: InputBorder.none,
                                hintStyle: TextStyle(
                                  color: AppThemeService().secondaryTextColor,
                                  fontSize: 15,
                                ),
                              ),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppThemeService().primaryTextColor,
                              ),
                              onChanged: (val) =>
                                  setDialogState(() => query = val),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppThemeService().inputFillColor,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: AppThemeService().borderColor,
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              'ESC',
                              style: TextStyle(
                                fontSize: 10,
                                color: AppThemeService().secondaryTextColor,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Divider(color: AppThemeService().borderColor, height: 20),
                      Flexible(
                        child: filtered.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(32),
                                child: Center(
                                  child: Text(
                                    'No matching modules found',
                                    style: TextStyle(color: AppThemeService().secondaryTextColor),
                                  ),
                                ),
                              )
                            : ListView.builder(
                                shrinkWrap: true,
                                itemCount: filtered.length,
                                itemBuilder: (ctx, i) {
                                  final m = filtered[i];
                                  final isCurrent = _selectedIndex == m.index;
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 6),
                                    decoration: BoxDecoration(
                                      color: isCurrent
                                          ? AppThemeService().tabSelectedSoftColor
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: isCurrent
                                            ? AppThemeService().tabIndicatorColor.withValues(alpha: 0.3)
                                            : Colors.transparent,
                                        width: 0.8,
                                      ),
                                    ),
                                    child: ListTile(
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      dense: true,
                                      leading: Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: m.color.withValues(
                                            alpha: 0.12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Icon(
                                          m.icon,
                                          color: m.color,
                                          size: 20,
                                        ),
                                      ),
                                      title: Text(
                                        m.title,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: isCurrent
                                              ? AppThemeService().tabIndicatorColor
                                              : AppThemeService().primaryTextColor,
                                        ),
                                      ),
                                      subtitle: Text(
                                        m.subtitle,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppThemeService().secondaryTextColor,
                                        ),
                                      ),
                                      trailing: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppThemeService().inputFillColor,
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          border: Border.all(
                                            color: AppThemeService().borderColor,
                                            width: 0.8,
                                          ),
                                        ),
                                        child: Text(
                                          m.shortcut,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: AppThemeService().secondaryTextColor,
                                          ),
                                        ),
                                      ),
                                      onTap: () {
                                        Navigator.pop(dialogCtx);
                                        _navigate(m.index);
                                      },
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppVisualMode>(
      valueListenable: AppThemeService().modeNotifier,
      builder: (context, currentVisualMode, _) {
        final lazyScreens = _getLazyIndexedScreens();

        final shortcutBindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (_selectedIndex != 0) _navigate(0);
      },
      const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
          _showQuickModuleSwitcher(context),
      const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
          _showQuickModuleSwitcher(context),
      const SingleActivator(LogicalKeyboardKey.keyB, control: true): () {
        setState(() => _sidebarCollapsed = !_sidebarCollapsed);
      },
      const SingleActivator(LogicalKeyboardKey.keyB, meta: true): () {
        setState(() => _sidebarCollapsed = !_sidebarCollapsed);
      },
      const SingleActivator(LogicalKeyboardKey.digit1, alt: true): () =>
          _navigate(0),
      const SingleActivator(LogicalKeyboardKey.digit2, alt: true): () =>
          _navigate(1),
      const SingleActivator(LogicalKeyboardKey.digit3, alt: true): () =>
          _navigate(2),
      const SingleActivator(LogicalKeyboardKey.digit4, alt: true): () =>
          _navigate(3),
      const SingleActivator(LogicalKeyboardKey.digit5, alt: true): () =>
          _navigate(4),
      const SingleActivator(LogicalKeyboardKey.digit6, alt: true): () =>
          _navigate(5),
      const SingleActivator(LogicalKeyboardKey.digit7, alt: true): () =>
          _navigate(6),
      const SingleActivator(LogicalKeyboardKey.digit8, alt: true): () =>
          _navigate(7),
    };

    // ==========================================
    // 1. MOBILE LAYOUT (< 650px)
    // ==========================================
    if (ResponsiveLayout.isMobile(context)) {
      return CallbackShortcuts(
        bindings: shortcutBindings,
        child: Focus(
          autofocus: true,
          child: PopScope(
            canPop: !_busyActivitySelected && _selectedIndex == 0,
            onPopInvokedWithResult: (didPop, result) {
              if (didPop) return;
              if (_busyActivitySelected) {
                setState(() => _busyActivitySelected = false);
              } else if (_selectedIndex != 0) {
                _navigate(0);
              }
            },
            child: Scaffold(
              backgroundColor: AppThemeService().pageBackgroundColor,
              drawer: Drawer(
              backgroundColor: AppThemeService().sidebarBackgroundColor,
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppThemeService().sidebarBackgroundColor,
                        border: Border(
                          bottom: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                        ),
                      ),
                      child: AppBrandLogo.horizontal(
                        size: 32,
                        isDark: AppThemeService().isDark,
                        showSubtitle: true,
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        children: [
                          const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 6,
                            ),
                            child: Text(
                              'CORE OPERATIONS',
                              style: TextStyle(
                                color: Color(0xFF8E8E93),
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                          for (final m in _allModules.where(
                            (e) => e.category == 'Core Operations',
                          ))
                            if (m.shortTitle != 'Ledger' || AuthSecurityService().canAccessLedger)
                              _buildDrawerItem(m),
                          Divider(color: AppThemeService().borderColor, height: 24),
                          const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 6,
                            ),
                            child: Text(
                              'AI & AUTOMATION',
                              style: TextStyle(
                                color: Color(0xFF8E8E93),
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                          for (final m in _allModules.where(
                            (e) => e.category == 'AI & Automation',
                          ))
                            _buildDrawerItem(m),
                          Divider(color: AppThemeService().borderColor, height: 24),
                          const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 6,
                            ),
                            child: Text(
                              'SYSTEM & PREFERENCES',
                              style: TextStyle(
                                color: Color(0xFF8E8E93),
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                          for (final m in _allModules.where(
                            (e) => e.category == 'System & Preferences',
                          ))
                            _buildDrawerItem(m),
                          Divider(color: AppThemeService().borderColor, height: 24),
                          const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 6,
                            ),
                            child: Text(
                              'SYSTEM & DIAGNOSTICS',
                              style: TextStyle(
                                color: Color(0xFF8E8E93),
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                          ListTile(
                            dense: true,
                            leading: const Icon(
                              Icons.history_rounded,
                              color: Color(0xFF8E8E93),
                              size: 20,
                            ),
                            title: Text(
                              'BUSY Sync Activity',
                              style: TextStyle(
                                color: AppThemeService().primaryTextColor,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              setState(() => _busyActivitySelected = true);
                            },
                          ),
                        ],
                      ),
                    ),
                    StreamBuilder<bool>(
                      stream: SupabaseService().cloudConnectedStream,
                      initialData: SupabaseService().isCloudConnected,
                      builder: (ctx, snapshot) {
                        final isCloud = snapshot.data ?? false;
                        return Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppThemeService().sidebarBackgroundColor,
                            border: Border(top: BorderSide(color: AppThemeService().borderColor, width: 0.8)),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.circle,
                                size: 10,
                                color: isCloud
                                    ? const Color(0xFF34C759)
                                    : const Color(0xFFFF9500),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                isCloud
                                    ? 'Cloud Sync Active'
                                    : 'Local Cache Active',
                                style: const TextStyle(
                                  color: Color(0xFF8E8E93),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            body: SafeArea(
              child: Stack(
                children: [
                  IndexedStack(
                    index: _selectedIndex,
                    children: lazyScreens,
                  ),
                  if (_busyActivitySelected) _buildBusyActivityContent(),
                ],
              ),
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _mobileNavIndex,
              onDestinationSelected: (barIndex) {
                switch (barIndex) {
                  case 0:
                    _navigate(0); // Dashboard
                    break;
                  case 1:
                    _navigate(1); // Database
                    break;
                  case 2:
                    if (AuthSecurityService().canAccessLedger) {
                      _navigate(5); // Party Accounts & Ledger
                    } else {
                      _navigate(2); // Label Maker Pro
                    }
                    break;
                  case 3:
                    _navigate(3); // Barcode Scanner
                    break;
                  case 4:
                    _showMobileMenuSheet(context); // Modules
                    break;
                }
              },
              backgroundColor: AppThemeService().sidebarBackgroundColor,
              elevation: 0,
              indicatorColor: AppThemeService().tabSelectedSoftColor,
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.dashboard_outlined, color: Color(0xFF8E8E93)),
                  selectedIcon: Icon(
                    Icons.dashboard_rounded,
                    color: AppThemeService().tabIndicatorColor,
                  ),
                  label: 'Dashboard',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.inventory_2_outlined, color: Color(0xFF8E8E93)),
                  selectedIcon: Icon(
                    Icons.inventory_2_rounded,
                    color: AppThemeService().tabIndicatorColor,
                  ),
                  label: 'Database',
                ),
                if (AuthSecurityService().canAccessLedger)
                  NavigationDestination(
                    icon: const Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF8E8E93)),
                    selectedIcon: Icon(
                      Icons.account_balance_wallet_rounded,
                      color: AppThemeService().tabIndicatorColor,
                    ),
                    label: 'Ledger',
                  )
                else
                  NavigationDestination(
                    icon: const Icon(Icons.print_outlined, color: Color(0xFF8E8E93)),
                    selectedIcon: Icon(
                      Icons.print_rounded,
                      color: AppThemeService().tabIndicatorColor,
                    ),
                    label: 'Labels',
                  ),
                NavigationDestination(
                  icon: const Icon(Icons.qr_code_scanner_outlined, color: Color(0xFF8E8E93)),
                  selectedIcon: Icon(
                    Icons.qr_code_scanner_rounded,
                    color: AppThemeService().tabIndicatorColor,
                  ),
                  label: 'Scanner',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.grid_view_rounded, color: Color(0xFF8E8E93)),
                  selectedIcon: Icon(
                    Icons.grid_view_rounded,
                    color: AppThemeService().tabIndicatorColor,
                  ),
                  label: 'Modules',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

    // ==========================================
    // 2. TABLET LAYOUT (650px - 1024px)
    // ==========================================
    if (ResponsiveLayout.isTablet(context)) {
      final visibleModules = _allModules
          .where((m) => m.shortTitle != 'Ledger' || AuthSecurityService().canAccessLedger)
          .toList();
      int railIndex = visibleModules.indexWhere((m) => m.index == _selectedIndex);
      if (railIndex < 0) railIndex = 0;

      return CallbackShortcuts(
        bindings: shortcutBindings,
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: AppThemeService().pageBackgroundColor,
            body: Row(
              children: [
                NavigationRail(
                  backgroundColor: AppThemeService().sidebarBackgroundColor,
                  selectedIndex: railIndex,
                  onDestinationSelected: (railIdx) {
                    if (railIdx >= 0 && railIdx < visibleModules.length) {
                      _navigate(visibleModules[railIdx].index);
                    }
                  },
                  labelType: NavigationRailLabelType.selected,
                  selectedIconTheme: IconThemeData(color: AppThemeService().tabSelectedTextColor),
                  unselectedIconTheme: IconThemeData(
                    color: AppThemeService().secondaryTextColor,
                  ),
                  indicatorColor: AppThemeService().tabSelectedColor,
                  selectedLabelTextStyle: TextStyle(
                    color: AppThemeService().tabIndicatorColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                  unselectedLabelTextStyle: TextStyle(
                    color: AppThemeService().secondaryTextColor,
                    fontSize: 10,
                  ),
                  leading: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: InkWell(
                      onTap: () => _navigate(0),
                      child: const AppBrandLogo.emblem(size: 38),
                    ),
                  ),
                  trailing: Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 16.0),
                        child: StreamBuilder<bool>(
                          stream: SupabaseService().cloudConnectedStream,
                          initialData: SupabaseService().isCloudConnected,
                          builder: (context, snapshot) {
                            final isCloud = snapshot.data ?? false;
                            return Tooltip(
                              message: isCloud
                                  ? 'Cloud Sync Active (Supabase)'
                                  : 'Local Cache Active',
                              child: Icon(
                                Icons.circle,
                                color: isCloud
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFF59E0B),
                                size: 12,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                  destinations: [
                    for (final m in visibleModules)
                      NavigationRailDestination(
                        icon: Icon(m.icon),
                        label: Text(m.shortTitle),
                      ),
                  ],
                ),
                VerticalDivider(
                  thickness: 0.8,
                  width: 0.8,
                  color: AppThemeService().borderColor,
                ),
                Expanded(
                  child: Stack(
                    children: [
                      IndexedStack(
                        index: _selectedIndex,
                        children: lazyScreens,
                      ),
                      if (_busyActivitySelected) _buildBusyActivityContent(),
                    ],
                  ),
                ),
              ],
            ),
            bottomNavigationBar: _buildBusyActivityBottomTab(),
          ),
        ),
      );
    }

    // ==========================================
    // 3. DESKTOP / PC LAYOUT (>= 1024px)
    // ==========================================
    return CallbackShortcuts(
      bindings: shortcutBindings,
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              // 1. Ambient Background Layer (Liquid Glass mesh or Deep Space Dark or Clean Light)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: AppThemeService().isGlass
                        ? null
                        : AppThemeService().pageBackgroundColor,
                    gradient: AppThemeService().isGlass
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFFEBF1F9),
                              Color(0xFFF3EEF9),
                              Color(0xFFE9EEF6),
                            ],
                          )
                        : null,
                  ),
                ),
              ),
              Row(
                children: [
                  // MACOS INSPIRED SIDEBAR (COLLAPSIBLE)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeInOut,
                    width: _sidebarCollapsed ? 68 : 280,
                      decoration: BoxDecoration(
                        color: AppThemeService().sidebarBackgroundColor,
                        border: Border(
                          right: BorderSide(
                            color: AppThemeService().borderColor,
                            width: 0.8,
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                        // BRANDING / LOGO AREA (1-CLICK HOME TO DASHBOARD)
                        Container(
                          padding: EdgeInsets.symmetric(
                            vertical: _sidebarCollapsed ? 14 : 18,
                            horizontal: _sidebarCollapsed ? 8 : 14,
                          ),
                          decoration: BoxDecoration(
                            color: AppThemeService().sidebarBackgroundColor,
                            border: Border(
                              bottom: BorderSide(
                                color: AppThemeService().borderColor,
                                width: 0.8,
                              ),
                            ),
                          ),
                          child: _sidebarCollapsed
                              ? Column(
                                  children: [
                                    Tooltip(
                                      message: 'Home (Dashboard)',
                                      child: InkWell(
                                        onTap: () => _navigate(0),
                                        borderRadius: BorderRadius.circular(8),
                                        child: const AppBrandLogo.emblem(size: 34),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Tooltip(
                                      message: 'Expand Sidebar (Ctrl+B)',
                                      child: InkWell(
                                        onTap: () => setState(() => _sidebarCollapsed = false),
                                        borderRadius: BorderRadius.circular(6),
                                        child: Container(
                                          padding: const EdgeInsets.all(4),
                                          decoration: BoxDecoration(
                                            color: AppThemeService().inputFillColor,
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: const Icon(
                                            Icons.chevron_right_rounded,
                                            color: Color(0xFF8E8E93),
                                            size: 18,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : Row(
                                  children: [
                                    Expanded(
                                      child: Tooltip(
                                        message: 'Home (Dashboard)',
                                        child: InkWell(
                                          onTap: () => _navigate(0),
                                          borderRadius: BorderRadius.circular(8),
                                          child: AppBrandLogo.horizontal(
                                            size: 34,
                                            isDark: AppThemeService().isDark,
                                            showSubtitle: true,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Tooltip(
                                      message: 'Collapse Sidebar (Ctrl+B)',
                                      child: IconButton(
                                        icon: const Icon(
                                          Icons.chevron_left_rounded,
                                          color: Color(0xFF8E8E93),
                                          size: 20,
                                        ),
                                        onPressed: () => setState(() => _sidebarCollapsed = true),
                                      ),
                                    ),
                                  ],
                                ),
                        ),

                        // QUICK JUMP / COMMAND PALETTE TRIGGER
                        _sidebarCollapsed
                            ? Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                child: Tooltip(
                                  message: 'Quick Jump Workspace (Ctrl+K)',
                                  child: InkWell(
                                    onTap: () => _showQuickModuleSwitcher(context),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: AppThemeService().cardBackgroundColor,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: AppThemeService().borderColor, width: 0.8),
                                      ),
                                      child: const Center(
                                        child: Icon(Icons.search, size: 18, color: Color(0xFF8E8E93)),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: () => _showQuickModuleSwitcher(context),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 9,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppThemeService().cardBackgroundColor,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: AppThemeService().borderColor,
                                          width: 0.8,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(alpha: AppThemeService().isDark ? 0.2 : 0.03),
                                            blurRadius: 4,
                                            offset: const Offset(0, 1),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.search,
                                            size: 16,
                                            color: Color(0xFF8E8E93),
                                          ),
                                          const SizedBox(width: 8),
                                          const Expanded(
                                            child: Text(
                                              'Quick Jump...',
                                              style: TextStyle(
                                                color: Color(0xFF8E8E93),
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w400,
                                              ),
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                            decoration: BoxDecoration(
                                              color: AppThemeService().inputFillColor,
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: const Text(
                                              'Ctrl+K',
                                              style: TextStyle(
                                                color: Color(0xFF8E8E93),
                                                fontSize: 10,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                        // SCROLLABLE MENU
                        Expanded(
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!_sidebarCollapsed)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                      vertical: 6,
                                    ),
                                    child: Text(
                                      'CORE OPERATIONS',
                                      style: TextStyle(
                                        color: AppThemeService().secondaryTextColor,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.2,
                                      ),
                                    ),
                                  )
                                else
                                  Divider(color: AppThemeService().borderColor, height: 12, indent: 14, endIndent: 14),
                                for (final m in _allModules.where(
                                  (e) => e.category == 'Core Operations',
                                ))
                                  if (m.shortTitle != 'Ledger' || AuthSecurityService().canAccessLedger)
                                    _buildMenuItem(
                                      m.index,
                                      m.icon,
                                      m.title,
                                      m.subtitle,
                                      m.shortcut,
                                    ),
                                const SizedBox(height: 12),
                                if (!_sidebarCollapsed)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                      vertical: 6,
                                    ),
                                    child: Text(
                                      'AI & AUTOMATION',
                                      style: TextStyle(
                                        color: AppThemeService().secondaryTextColor,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.2,
                                      ),
                                    ),
                                  )
                                else
                                  Divider(color: AppThemeService().borderColor, height: 12, indent: 14, endIndent: 14),
                                for (final m in _allModules.where(
                                  (e) => e.category == 'AI & Automation',
                                ))
                                  _buildMenuItem(
                                    m.index,
                                    m.icon,
                                    m.title,
                                    m.subtitle,
                                    m.shortcut,
                                  ),
                                const SizedBox(height: 12),
                                if (!_sidebarCollapsed)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                      vertical: 6,
                                    ),
                                    child: Text(
                                      'SYSTEM & PREFERENCES',
                                      style: TextStyle(
                                        color: AppThemeService().secondaryTextColor,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.2,
                                      ),
                                    ),
                                  )
                                else
                                  Divider(color: AppThemeService().borderColor, height: 12, indent: 14, endIndent: 14),
                                for (final m in _allModules.where(
                                  (e) => e.category == 'System & Preferences',
                                ))
                                  _buildMenuItem(
                                    m.index,
                                    m.icon,
                                    m.title,
                                    m.subtitle,
                                    m.shortcut,
                                  ),
                                const SizedBox(height: 16),
                              ],
                            ),
                          ),
                        ),

                        // SYSTEM STATUS & FOOTER
                        StreamBuilder<bool>(
                          stream: SupabaseService().cloudConnectedStream,
                          initialData: SupabaseService().isCloudConnected,
                          builder: (context, snapshot) {
                            final isCloud = snapshot.data ?? false;
                            if (_sidebarCollapsed) {
                              return Container(
                                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: AppThemeService().sidebarBackgroundColor,
                                  border: Border(
                                    top: BorderSide(
                                      color: AppThemeService().borderColor,
                                      width: 0.8,
                                    ),
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Tooltip(
                                      message: isCloud ? 'Cloud Sync Live (Supabase)' : 'Local Cache Active',
                                      child: Container(
                                        width: 10,
                                        height: 10,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isCloud
                                              ? const Color(0xFF34C759)
                                              : const Color(0xFFFF9500),
                                          boxShadow: [
                                            BoxShadow(
                                              color: (isCloud
                                                      ? const Color(0xFF34C759)
                                                      : const Color(0xFFFF9500))
                                                  .withValues(alpha: 0.4),
                                              blurRadius: 6,
                                              spreadRadius: 1,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (Platform.isWindows) ...[
                                      const SizedBox(height: 12),
                                      Tooltip(
                                        message: 'Quit App',
                                        child: InkWell(
                                          onTap: () => _showQuitAppDialog(context),
                                          borderRadius: BorderRadius.circular(6),
                                          child: Container(
                                            padding: const EdgeInsets.all(5),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFF3B30).withValues(alpha: 0.1),
                                              borderRadius: BorderRadius.circular(6),
                                              border: Border.all(
                                                color: const Color(0xFFFF3B30).withValues(alpha: 0.25),
                                              ),
                                            ),
                                            child: const Icon(
                                              Icons.power_settings_new_rounded,
                                              size: 14,
                                              color: Color(0xFFFF3B30),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            }
                            return Container(
                              padding: const EdgeInsets.all(16),
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: AppThemeService().sidebarBackgroundColor,
                                border: Border(
                                  top: BorderSide(
                                    color: AppThemeService().borderColor,
                                    width: 0.8,
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isCloud
                                          ? const Color(0xFF34C759)
                                          : const Color(0xFFFF9500),
                                      boxShadow: [
                                        BoxShadow(
                                          color: (isCloud
                                                  ? const Color(0xFF34C759)
                                                  : const Color(0xFFFF9500))
                                              .withValues(alpha: 0.4),
                                          blurRadius: 6,
                                          spreadRadius: 1,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isCloud
                                              ? 'CLOUD SYNC LIVE'
                                              : 'LOCAL CACHE',
                                          style: TextStyle(
                                            color: AppThemeService().primaryTextColor,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.6,
                                          ),
                                        ),
                                        Text(
                                          isCloud
                                              ? 'Supabase Realtime'
                                              : 'Offline • Auto-save',
                                          style: const TextStyle(
                                            color: Color(0xFF8E8E93),
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppThemeService().inputFillColor,
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(color: AppThemeService().borderColor, width: 0.8),
                                    ),
                                    child: Text(
                                      'v${AppUpdateService.currentVersion}',
                                      style: TextStyle(
                                        color: AppThemeService().secondaryTextColor,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (Platform.isWindows) ...[
                                    const SizedBox(width: 8),
                                    Tooltip(
                                      message: 'Quit App (Close from Background)',
                                      child: InkWell(
                                        onTap: () => _showQuitAppDialog(context),
                                        borderRadius: BorderRadius.circular(6),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFF3B30).withValues(alpha: 0.08),
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(
                                              color: const Color(0xFFFF3B30).withValues(alpha: 0.25),
                                            ),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.power_settings_new_rounded,
                                                size: 12,
                                                color: Color(0xFFF87171),
                                              ),
                                              SizedBox(width: 4),
                                              Text(
                                                'Quit',
                                                style: TextStyle(
                                                  color: Color(0xFFF87171),
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                  // MAIN CONTENT AREA
                  Expanded(
                    child: Stack(
                      children: [
                        IndexedStack(
                          index: _selectedIndex,
                          children: lazyScreens,
                        ),
                        if (_busyActivitySelected) _buildBusyActivityContent(),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          bottomNavigationBar: _buildBusyActivityBottomTab(),
        ),
      ),
    );
      },
    );
  }

  Widget _buildAccessDeniedScreen(String moduleTitle) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: AppThemeService().cardBackgroundColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppThemeService().borderColor),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: AppThemeService().isDark ? 0.35 : 0.04),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFF9500).withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.lock_rounded,
                color: Color(0xFFFF9500),
                size: 36,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              '$moduleTitle Restricted',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppThemeService().primaryTextColor,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'This module contains confidential party accounts and financial records. Only authorized Admins can view this information.',
              style: TextStyle(fontSize: 13, color: AppThemeService().secondaryTextColor, height: 1.4),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: () => AuthSecurityService().showRoleSwitcherDialog(context),
              icon: const Icon(Icons.key_rounded, size: 16),
              label: const Text('Unlock with Admin PIN'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppThemeService().tabSelectedColor,
                foregroundColor: AppThemeService().tabSelectedTextColor,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDrawerItem(_ModuleMeta m) {
    final isSelected = _selectedIndex == m.index;
    return ListTile(
      dense: true,
      leading: Icon(
        m.icon,
        color: isSelected ? AppThemeService().tabIndicatorColor : const Color(0xFF8E8E93),
        size: 20,
      ),
      title: Text(
        m.title,
        style: TextStyle(
          color: isSelected ? AppThemeService().tabIndicatorColor : AppThemeService().primaryTextColor,
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
          fontSize: 13,
          letterSpacing: -0.2,
        ),
      ),
      trailing: Text(
        m.shortcut,
        style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 10, fontWeight: FontWeight.w500),
      ),
      onTap: () {
        Navigator.pop(context);
        _navigate(m.index);
      },
    );
  }

  // Helper widget to draw sleek pill-style menu buttons on Desktop (macOS style)
  Widget _buildMenuItem(
    int index,
    IconData icon,
    String title,
    String subtitle,
    String shortcut,
  ) {
    bool isActive = _selectedIndex == index;

    if (_sidebarCollapsed) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Tooltip(
          message: '$title ($shortcut)',
          preferBelow: false,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              onTap: () => _navigate(index),
              borderRadius: BorderRadius.circular(10),
              hoverColor: AppThemeService().borderColor.withValues(alpha: 0.3),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isActive
                      ? AppThemeService().tabSelectedColor
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: isActive
                      ? [
                          BoxShadow(
                            color: AppThemeService().tabSelectedColor.withValues(alpha: 0.28),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Center(
                  child: Icon(
                    icon,
                    color: isActive ? AppThemeService().tabSelectedTextColor : AppThemeService().secondaryTextColor,
                    size: 20,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2.5),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: () => _navigate(index),
          borderRadius: BorderRadius.circular(10),
          hoverColor: AppThemeService().borderColor.withValues(alpha: 0.3),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: isActive
                  ? AppThemeService().tabSelectedColor
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              boxShadow: isActive
                  ? [
                      BoxShadow(
                        color: AppThemeService().tabSelectedColor.withValues(alpha: 0.25),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: isActive
                        ? AppThemeService().tabSelectedTextColor.withValues(alpha: 0.22)
                        : AppThemeService().inputFillColor,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isActive
                          ? Colors.transparent
                          : AppThemeService().borderColor,
                      width: 0.8,
                    ),
                  ),
                  child: Icon(
                    icon,
                    color: isActive ? AppThemeService().tabSelectedTextColor : AppThemeService().tabIndicatorColor,
                    size: 17,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: isActive
                              ? AppThemeService().tabSelectedTextColor
                              : AppThemeService().primaryTextColor,
                          fontSize: 13,
                          fontWeight: isActive
                              ? FontWeight.w600
                              : FontWeight.w500,
                          letterSpacing: -0.2,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: isActive
                              ? AppThemeService().tabSelectedTextColor.withValues(alpha: 0.82)
                              : AppThemeService().secondaryTextColor,
                          fontSize: 10.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (isActive)
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppThemeService().tabSelectedTextColor,
                    ),
                  )
                else
                  Text(
                    shortcut,
                    style: TextStyle(
                      color: AppThemeService().secondaryTextColor,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showQuitAppDialog(BuildContext context) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.power_settings_new_rounded, color: Color(0xFFEF4444)),
            SizedBox(width: 10),
            Text('Quit BusyBridge ERP?'),
          ],
        ),
        content: const Text(
          'Do you want to hide the app to the Windows notification tray (so BUSY sync keeps running in the background), or quit completely?',
          style: TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, 'cancel'),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogCtx, 'hide'),
            child: const Text('Hide to Tray'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(dialogCtx, 'quit'),
            child: const Text('Quit Completely'),
          ),
        ],
      ),
    );

    if (choice == 'hide') {
      await windowManager.hide();
    } else if (choice == 'quit') {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    }
  }
}
