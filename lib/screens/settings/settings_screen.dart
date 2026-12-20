import 'dart:io';
import 'package:flutter/material.dart';
import '../../services/app_settings_service.dart';
import '../../services/app_theme_service.dart';
import '../../services/app_update_service.dart';
import '../../services/auth_security_service.dart';
import '../../services/supabase_service.dart';
import '../../utils/responsive_layout.dart';
import '../../widgets/apple_glass_card.dart';
import '../../widgets/app_update_dialog.dart';

class SettingsScreen extends StatefulWidget {
  final void Function(int index)? onNavigate;

  const SettingsScreen({super.key, this.onNavigate});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _themeService = AppThemeService();
  final _authService = AuthSecurityService();
  final _settingsService = AppSettingsService();
  final _updateService = AppUpdateService();

  bool _isCheckingUpdate = false;
  String _updateCheckFeedback = '';
  Color _feedbackColor = Colors.green;

  @override
  void initState() {
    super.initState();
    _themeService.modeNotifier.addListener(_onThemeChanged);
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _themeService.modeNotifier.removeListener(_onThemeChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = ResponsiveLayout.isMobile(context);
    final theme = _themeService;

    return Scaffold(
      backgroundColor: theme.pageBackgroundColor,
      appBar: isMobile
          ? AppBar(
              backgroundColor: theme.headerBackgroundColor,
              elevation: 0,
              leading: widget.onNavigate != null
                  ? IconButton(
                      icon: const Icon(Icons.arrow_back_rounded),
                      tooltip: 'Back to Dashboard',
                      onPressed: () => widget.onNavigate!(0),
                    )
                  : null,
              title: Text(
                'Settings & Preferences',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: theme.primaryTextColor),
              ),
              centerTitle: false,
              actions: [
                IconButton(
                  icon: const Icon(Icons.refresh_rounded),
                  tooltip: 'Refresh Status',
                  onPressed: () => setState(() {}),
                ),
              ],
            )
          : null,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 14 : 32,
            vertical: isMobile ? 14 : 28,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!isMobile) ...[
                    _buildDesktopHeader(),
                    const SizedBox(height: 24),
                  ],

                  // 1. App Style & Visual Mode
                  _buildThemeSection(isMobile),
                  const SizedBox(height: 20),

                  // 2. Role & Security Access (Admin vs Warehouse Staff)
                  _buildRoleSecuritySection(isMobile),
                  const SizedBox(height: 20),

                  // 3. Device Performance & AI Controls
                  _buildDevicePerformanceSection(isMobile),
                  const SizedBox(height: 20),

                  // 4. System & Cloud Diagnostics
                  _buildSystemInfoSection(isMobile),
                  const SizedBox(height: 20),

                  // 5. In-App Updates & Version Management
                  _buildAppUpdateSection(isMobile),
                  const SizedBox(height: 30),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopHeader() {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF2563EB).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(
            Icons.settings_suggest_rounded,
            color: Color(0xFF2563EB),
            size: 28,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Settings & Preferences',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: _themeService.primaryTextColor,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Visual theme, role-based security permissions & device performance mode',
                style: TextStyle(
                  fontSize: 13,
                  color: _themeService.secondaryTextColor,
                ),
              ),
            ],
          ),
        ),
        if (widget.onNavigate != null)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              side: BorderSide(color: _themeService.borderColor),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => widget.onNavigate!(0),
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: const Text('Back to Dashboard'),
          ),
      ],
    );
  }

  // ===========================================================================
  // SECTION 1: APPEARANCE & THEME MODES
  // ===========================================================================
  Widget _buildThemeSection(bool isMobile) {
    return AppleGlassCard(
      padding: EdgeInsets.all(isMobile ? 14 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            icon: Icons.palette_rounded,
            title: 'Visual Experience & Appearance',
            subtitle: 'Choose between 6 curated high-contrast light, dark, glass, and atmospheric themes',
            color: const Color(0xFF8B5CF6),
          ),
          const SizedBox(height: 14),
          ValueListenableBuilder<AppVisualMode>(
            valueListenable: _themeService.modeNotifier,
            builder: (context, currentMode, _) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth < 720 ? 3 : 6;
                      final ratio = constraints.maxWidth < 450 ? 1.08 : 1.25;

                      return GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: ratio,
                        ),
                        itemCount: AppVisualMode.values.length,
                        itemBuilder: (context, i) {
                          final mode = AppVisualMode.values[i];
                          return _buildCompactThemeTile(mode, currentMode == mode, isMobile);
                        },
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: _themeService.inputFillColor,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _themeService.borderColor, width: 0.8),
                    ),
                    child: Row(
                      children: [
                        Icon(currentMode.icon, size: 16, color: _themeService.accentColor),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${currentMode.displayName}: ${currentMode.description}',
                            style: TextStyle(
                              fontSize: 11,
                              color: _themeService.secondaryTextColor,
                              height: 1.3,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCompactThemeTile(AppVisualMode mode, bool isSelected, bool isMobile) {
    const activeBorderColor = Color(0xFF007AFF);
    final cardBg = mode.previewCardColor;
    final iconColor = mode.previewAccentColor;
    final textColor = mode.previewTextColor;
    final palette = mode.paletteColors;

    return InkWell(
      onTap: () => _themeService.setMode(mode),
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.symmetric(
          horizontal: isMobile ? 8 : 10,
          vertical: isMobile ? 8 : 10,
        ),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? activeBorderColor : mode.previewBorderColor,
            width: isSelected ? 2.2 : 0.9,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: activeBorderColor.withValues(alpha: 0.35),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.10),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(mode.icon, color: iconColor, size: isMobile ? 13 : 15),
                ),
                if (isSelected)
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Color(0xFF007AFF),
                    size: 15,
                  )
                else
                  Icon(
                    Icons.circle_outlined,
                    color: textColor.withValues(alpha: 0.35),
                    size: 13,
                  ),
              ],
            ),
            Expanded(
              child: Center(
                child: Text(
                  isMobile ? mode.shortName : mode.displayName,
                  style: TextStyle(
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                    fontSize: isMobile ? 11 : 12,
                    color: textColor,
                    letterSpacing: -0.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 4.5,
                child: Row(
                  children: palette
                      .map(
                        (c) => Expanded(
                          child: Container(color: c),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // SECTION 2: ROLE & SECURITY ACCESS (ADMIN VS WAREHOUSE STAFF)
  // ===========================================================================
  Widget _buildRoleSecuritySection(bool isMobile) {
    return AppleGlassCard(
      padding: EdgeInsets.all(isMobile ? 16 : 22),
      child: ValueListenableBuilder<UserRole>(
        valueListenable: _authService.roleNotifier,
        builder: (context, currentRole, _) {
          final isAdmin = currentRole == UserRole.admin;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader(
                icon: Icons.shield_rounded,
                title: 'Role & Security Permissions',
                subtitle: 'Switch role or configure encrypted Admin PIN protection',
                color: currentRole.color,
              ),
              const SizedBox(height: 16),

              // Active Role Status Banner
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: currentRole.color.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: currentRole.color.withValues(alpha: 0.3),
                    width: 1.2,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: currentRole.color.withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(currentRole.icon, color: currentRole.color, size: 24),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                currentRole.displayName,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                  color: currentRole.color,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: currentRole.color.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  isAdmin ? 'FULL ACCESS' : 'RESTRICTED',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: currentRole.color,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            isAdmin
                                ? 'Full administrative rights: catalog editing, ledger accounts, costs & pricing.'
                                : 'Warehouse mode: barcode scanning & stock viewing only. Financial data hidden.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: _themeService.secondaryTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Action Buttons: Switch Role + Change Admin PIN
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: currentRole.color,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 0,
                    ),
                    onPressed: () => _authService.showRoleSwitcherDialog(context),
                    icon: Icon(
                      isAdmin ? Icons.lock_outline_rounded : Icons.lock_open_rounded,
                      size: 17,
                    ),
                    label: Text(
                      isAdmin ? 'Lock to Warehouse Staff' : 'Unlock Administrator Role',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _themeService.primaryTextColor,
                      side: BorderSide(color: _themeService.borderColor),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => _authService.showSetPinDialog(context),
                    icon: const Icon(Icons.password_rounded, size: 17),
                    label: const Text(
                      'Change Admin PIN',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Permissions Checklist
              _buildPermissionsMatrix(isAdmin),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPermissionsMatrix(bool isAdmin) {
    final permissions = [
      ('Kiosk Camera Barcode Scan', true, 'Fast inventory audits and check-in / check-out'),
      ('View Physical Stock Quantities', true, 'Available units, low stock warnings & reorder requirements'),
      ('View Landed Purchase Prices & Margins', isAdmin, 'Hidden from staff to protect profit margins at counter'),
      ('Access Party Ledgers & BUSY Financial Statements', isAdmin, 'Voucher statements, debit/credit and customer balances'),
      ('Direct Catalog Stock Modifications', isAdmin, 'Staff requires Admin PIN approval for manual stock edits'),
    ];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _themeService.isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _themeService.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ACTIVE PERMISSIONS OVERVIEW',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
              color: _themeService.secondaryTextColor,
            ),
          ),
          const SizedBox(height: 8),
          ...permissions.map((p) {
            final allowed = p.$2;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    allowed ? Icons.check_circle_rounded : Icons.cancel_rounded,
                    color: allowed ? const Color(0xFF16A34A) : Colors.grey.shade400,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.$1,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: allowed
                                ? _themeService.primaryTextColor
                                : Colors.grey.shade500,
                          ),
                        ),
                        Text(
                          p.$3,
                          style: TextStyle(
                            fontSize: 10,
                            color: _themeService.secondaryTextColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // ===========================================================================
  // SECTION 3: DEVICE PERFORMANCE & AI TOGGLE (FOR LESS POWER DEVICES)
  // ===========================================================================
  Widget _buildDevicePerformanceSection(bool isMobile) {
    return AppleGlassCard(
      padding: EdgeInsets.all(isMobile ? 16 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            icon: Icons.bolt_rounded,
            title: 'Device Performance & AI Optimization',
            subtitle: 'Toggle resource-intensive features for mobile and low-power warehouse hardware',
            color: const Color(0xFFF59E0B),
          ),
          const SizedBox(height: 16),

          // 1. AI Functions & Scope Selector (Simple Toggle)
          AnimatedBuilder(
            animation: Listenable.merge([
              _settingsService.aiEnabledNotifier,
              _settingsService.isFewModeNotifier,
            ]),
            builder: (context, _) {
              final aiEnabled = _settingsService.isAiEnabled;
              final isFew = _settingsService.isFewMode;

              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: _themeService.isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _themeService.borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: aiEnabled
                                ? const Color(0xFF7C3AED).withValues(alpha: 0.15)
                                : Colors.grey.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.auto_awesome,
                            color: aiEnabled ? const Color(0xFF7C3AED) : Colors.grey,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    'AI Features (This Device)',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                      color: _themeService.primaryTextColor,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                    decoration: BoxDecoration(
                                      color: aiEnabled
                                          ? (isFew
                                              ? Colors.amber.withValues(alpha: 0.15)
                                              : const Color(0xFF7C3AED).withValues(alpha: 0.12))
                                          : Colors.grey.withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      aiEnabled ? (isFew ? 'FEW ONLY' : 'ALL ON') : 'ALL OFF',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                        color: aiEnabled
                                            ? (isFew ? Colors.amber.shade800 : const Color(0xFF7C3AED))
                                            : Colors.grey,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                aiEnabled
                                    ? (isFew
                                        ? 'Essential AI features only (low memory & battery)'
                                        : 'All AI features enabled for this device')
                                    : 'Turn off for low-power warehouse mobile devices',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: _themeService.secondaryTextColor,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: aiEnabled,
                          activeThumbColor: const Color(0xFF7C3AED),
                          onChanged: (val) {
                            _settingsService.setAiEnabled(val);
                            setState(() {});
                          },
                        ),
                      ],
                    ),

                    if (aiEnabled) ...[
                      const SizedBox(height: 10),
                      const Divider(height: 1),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text(
                            'AI Scope:',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _themeService.secondaryTextColor,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(
                                  value: 'all',
                                  label: Text('All Features', style: TextStyle(fontSize: 11)),
                                  icon: Icon(Icons.done_all_rounded, size: 14),
                                ),
                                ButtonSegment(
                                  value: 'few',
                                  label: Text('Few (Essential)', style: TextStyle(fontSize: 11)),
                                  icon: Icon(Icons.filter_list_rounded, size: 14),
                                ),
                              ],
                              selected: {isFew ? 'few' : 'all'},
                              onSelectionChanged: (set) {
                                _settingsService.setAiDeviceMode(set.first == 'few');
                                setState(() {});
                              },
                              style: const ButtonStyle(
                                visualDensity: VisualDensity.compact,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 12),

          // 2. Low Power Mode Toggle
          ValueListenableBuilder<bool>(
            valueListenable: _settingsService.lowPowerModeNotifier,
            builder: (context, lowPower, _) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: _themeService.isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _themeService.borderColor),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: lowPower
                            ? const Color(0xFF10B981).withValues(alpha: 0.15)
                            : Colors.grey.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.battery_charging_full_rounded,
                        color: lowPower ? const Color(0xFF10B981) : Colors.grey,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Warehouse Low-Power Mode',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: _themeService.primaryTextColor,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Limits visual transitions and heavy card repaint shaders for maximum fluidity on older warehouse tablets and phones.',
                            style: TextStyle(
                              fontSize: 11,
                              color: _themeService.secondaryTextColor,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: lowPower,
                      activeThumbColor: const Color(0xFF10B981),
                      onChanged: (val) {
                        _settingsService.setLowPowerMode(val);
                        setState(() {});
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // SECTION 4: SYSTEM & CLOUD DIAGNOSTICS
  // ===========================================================================
  Widget _buildSystemInfoSection(bool isMobile) {
    final isCloud = SupabaseService().isCloudConnected;
    final totalSkus = SupabaseService().allItems.length;
    final totalLogs = SupabaseService().allLogs.length;

    return AppleGlassCard(
      padding: EdgeInsets.all(isMobile ? 16 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            icon: Icons.info_outline_rounded,
            title: 'System & Cloud Status',
            subtitle: 'Engine status, cloud database connectivity and local storage cache',
            color: const Color(0xFF0284C7),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              _buildInfoBadge(
                'Platform',
                Platform.isWindows
                    ? 'Windows Native'
                    : (Platform.isAndroid ? 'Android Mobile' : (Platform.isIOS ? 'Apple iOS' : 'Desktop')),
                Icons.computer_rounded,
                const Color(0xFF2563EB),
              ),
              _buildInfoBadge(
                'Cloud Engine',
                isCloud ? 'Supabase Connected' : 'Local Cache Active',
                Icons.cloud_done_rounded,
                isCloud ? const Color(0xFF16A34A) : const Color(0xFFF59E0B),
              ),
              _buildInfoBadge(
                'Catalog SKUs',
                '$totalSkus Items',
                Icons.inventory_2_outlined,
                const Color(0xFF6366F1),
              ),
              _buildInfoBadge(
                'History Logs',
                '$totalLogs Logs',
                Icons.history_rounded,
                const Color(0xFF0F766E),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfoBadge(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label.toUpperCase(),
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.6,
                  color: color,
                ),
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _themeService.primaryTextColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: _themeService.primaryTextColor,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11.5,
                  color: _themeService.secondaryTextColor,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 5. IN-APP UPDATE SECTION
  // ---------------------------------------------------------------------------
  Widget _buildAppUpdateSection(bool isMobile) {
    return AppleGlassCard(
      padding: EdgeInsets.all(isMobile ? 16 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            icon: Icons.system_update_rounded,
            title: 'Application Version & In-App Updates',
            subtitle: '1-click in-app update engine for Windows PC, Android and iOS',
            color: const Color(0xFF2563EB),
          ),
          const SizedBox(height: 16),

          // Badges: Current Version, Channel & Engine
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              _buildInfoBadge(
                'Installed Version',
                _updateService.displayCurrentVersion,
                Icons.verified_rounded,
                const Color(0xFF16A34A),
              ),
              _buildInfoBadge(
                'Release Channel',
                'Production (Stable)',
                Icons.sensors_rounded,
                const Color(0xFF2563EB),
              ),
              _buildInfoBadge(
                'Update Engine',
                Platform.isWindows
                    ? 'Windows Auto-Swap'
                    : (Platform.isAndroid ? 'In-App Package Installer' : 'Shorebird OTA'),
                Icons.bolt_rounded,
                const Color(0xFFD97706),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Check for Updates Action Bar
          Row(
            children: [
              ElevatedButton.icon(
                onPressed: _isCheckingUpdate ? null : _handleManualUpdateCheck,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  elevation: 1,
                ),
                icon: _isCheckingUpdate
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : const Icon(Icons.sync_rounded, size: 18),
                label: Text(
                  _isCheckingUpdate ? 'Checking Cloud...' : 'Check for Updates',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
              if (_authService.isAdmin) ...[
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: () => _showPublishReleaseDialog(context),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.cloud_upload_outlined, size: 16, color: Color(0xFF475569)),
                  label: const Text(
                    'Publish Release (Admin)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
                  ),
                ),
              ],
            ],
          ),

          if (_updateCheckFeedback.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _feedbackColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _feedbackColor.withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _feedbackColor == Colors.green ? Icons.check_circle_rounded : Icons.info_outline_rounded,
                    size: 16,
                    color: _feedbackColor,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _updateCheckFeedback,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _feedbackColor,
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 12),

          // Auto-check toggle switch
          ValueListenableBuilder<bool>(
            valueListenable: _settingsService.autoCheckUpdatesNotifier,
            builder: (context, autoCheck, _) {
              return SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: autoCheck,
                activeTrackColor: const Color(0xFF2563EB),
                title: Text(
                  'Check for updates on launch',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: _themeService.primaryTextColor,
                  ),
                ),
                subtitle: Text(
                  'Silently queries the cloud registry on startup and gently prompts when a new release is available',
                  style: TextStyle(fontSize: 11.5, color: _themeService.secondaryTextColor),
                ),
                onChanged: (val) async {
                  await _settingsService.setAutoCheckUpdates(val);
                  setState(() {});
                },
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _handleManualUpdateCheck() async {
    setState(() {
      _isCheckingUpdate = true;
      _updateCheckFeedback = '';
    });

    final info = await _updateService.checkForUpdate(manual: true);

    if (!mounted) return;

    setState(() {
      _isCheckingUpdate = false;
      if (info == null) {
        _updateCheckFeedback = 'Could not verify updates. Check your internet connection.';
        _feedbackColor = const Color(0xFFD97706);
      } else if (info.hasUpdate) {
        _updateCheckFeedback = 'New version ${info.displayLatestVersion} is available!';
        _feedbackColor = const Color(0xFF2563EB);
        AppUpdateDialog.show(context, info);
      } else {
        _updateCheckFeedback = 'You are already running the latest version (${_updateService.displayCurrentVersion})!';
        _feedbackColor = const Color(0xFF16A34A);
      }
    });
  }

  Future<void> _showPublishReleaseDialog(BuildContext context) async {
    final verCtrl = TextEditingController(text: AppUpdateService.currentVersion);
    final buildCtrl = TextEditingController(text: '${AppUpdateService.currentBuildNumber + 1}');
    final notesCtrl = TextEditingController(
      text: '• Performance and stability enhancements\n• Real-time cloud sync improvements\n• Bug fixes and speed optimizations',
    );
    final winUrlCtrl = TextEditingController(text: 'https://github.com/your-username/busy_bridge_erp/releases/latest/download/busy_bridge_erp-windows-portable.zip');
    final apkUrlCtrl = TextEditingController(text: 'https://github.com/your-username/busy_bridge_erp/releases/latest/download/app-release.apk');
    final iosUrlCtrl = TextEditingController(text: '');
    bool isMandatory = false;

    try {
      await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.cloud_upload_rounded, color: Color(0xFF2563EB), size: 20),
                  ),
                  const SizedBox(width: 10),
                  const Text('Publish Release Registry', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: verCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Version Name',
                                hintText: '1.1.0',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 1,
                            child: TextField(
                              controller: buildCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Build #',
                                hintText: '2',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: notesCtrl,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: 'What’s New (Release Notes)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: winUrlCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Windows Patch ZIP / Installer URL',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: apkUrlCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Android APK Download URL',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: iosUrlCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Apple iOS TestFlight / App Store URL (Optional)',
                          hintText: 'https://testflight.apple.com/join/...',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: isMandatory,
                        activeColor: const Color(0xFF2563EB),
                        title: const Text('Mandatory Update', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        subtitle: const Text('Forces users to update before accessing the app', style: TextStyle(fontSize: 11)),
                        onChanged: (val) => setDlgState(() => isMandatory = val ?? false),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  onPressed: () async {
                    final newVer = verCtrl.text.trim();
                    final newBuild = int.tryParse(buildCtrl.text.trim()) ?? 1;
                    final notes = notesCtrl.text.trim();
                    final winUrl = winUrlCtrl.text.trim();
                    final apkUrl = apkUrlCtrl.text.trim();
                    final iosUrl = iosUrlCtrl.text.trim();

                    if (newVer.isEmpty) return;

                    if (winUrl.isEmpty && apkUrl.isEmpty && iosUrl.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          backgroundColor: Color(0xFFDC2626),
                          content: Text('Please provide at least a Windows, Android, or iOS update link.'),
                        ),
                      );
                      return;
                    }

                    final messenger = ScaffoldMessenger.of(context);
                    Navigator.of(ctx).pop();

                    final success = await _updateService.publishNewRelease(
                      newVersion: newVer,
                      newBuildNumber: newBuild,
                      releaseNotes: notes,
                      windowsUrl: winUrl.isNotEmpty ? winUrl : null,
                      androidUrl: apkUrl.isNotEmpty ? apkUrl : null,
                      iosUrl: iosUrl.isNotEmpty ? iosUrl : null,
                      isMandatory: isMandatory,
                    );

                    if (mounted) {
                      messenger.showSnackBar(
                        SnackBar(
                          backgroundColor: success ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                          content: Text(
                            success
                                ? 'Release v$newVer+$newBuild published to cloud registry successfully!'
                                : 'Failed to publish release. Check cloud connection.',
                          ),
                        ),
                      );
                      setState(() {});
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.cloud_upload_rounded, size: 16),
                  label: const Text('Publish to Cloud'),
                ),
              ],
            );
          },
        );
      },
    );
    } finally {
      verCtrl.dispose();
      buildCtrl.dispose();
      notesCtrl.dispose();
      winUrlCtrl.dispose();
      apkUrlCtrl.dispose();
    }
  }
}


