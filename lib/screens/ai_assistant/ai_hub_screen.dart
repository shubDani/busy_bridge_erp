import 'package:flutter/material.dart';

import 'ai_assistant_screen.dart';
import '../procurement/procurement_screen.dart';
import '../catalog/catalog_cleaner_screen.dart';
import '../invoice_intake/vendor_invoice_screen.dart';
import '../../services/app_settings_service.dart';
import '../../services/app_theme_service.dart';

/// Unified AI Intelligence Hub combining:
/// 1. Ask AI Assistant (Conversational warehouse copilot)
/// 2. AI Stock Reorder (Procurement, run-rate forecasts & PO creation)
/// 3. AI Catalog Cleaner (Smart duplicate detection & catalog cleaner)
/// 4. AI Bill Scanner (OCR invoice ingestion & item matching)
class AiHubScreen extends StatefulWidget {
  final int initialSubTab;
  final Function(int)? onNavigate;

  const AiHubScreen({
    super.key,
    this.initialSubTab = 0,
    this.onNavigate,
  });

  @override
  State<AiHubScreen> createState() => _AiHubScreenState();
}

class _AiHubScreenState extends State<AiHubScreen> {
  late int _activeSubTab;

  @override
  void initState() {
    super.initState();
    AppThemeService().modeNotifier.addListener(_onThemeChanged);
    _activeSubTab = widget.initialSubTab.clamp(0, 3);
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AppThemeService().modeNotifier.removeListener(_onThemeChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AiHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSubTab != widget.initialSubTab) {
      setState(() {
        _activeSubTab = widget.initialSubTab.clamp(0, 3);
      });
    }
  }

  void _setSubTab(int index) {
    if (_activeSubTab == index) return;
    setState(() => _activeSubTab = index);
  }

  void _handleChildNavigate(int tabIndex) {
    if (tabIndex == 4) {
      _setSubTab(1); // AI Reorder
    } else if (tabIndex == 5 || tabIndex == 7) {
      _setSubTab(3); // AI Bill Scanner
    } else if (tabIndex == 6) {
      _setSubTab(0); // AI Assistant
    } else {
      widget.onNavigate?.call(tabIndex);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 768;

    final segmentedPills = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SegmentedButton<int>(
        segments: const [
          ButtonSegment<int>(
            value: 0,
            icon: Icon(Icons.psychology_rounded, size: 16),
            label: Text('Ask AI Copilot', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
          ),
          ButtonSegment<int>(
            value: 1,
            icon: Icon(Icons.auto_awesome, size: 16),
            label: Text('AI Stock Reorder', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
          ),
          ButtonSegment<int>(
            value: 2,
            icon: Icon(Icons.auto_fix_high_rounded, size: 16),
            label: Text('AI Catalog Cleaner', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
          ),
          ButtonSegment<int>(
            value: 3,
            icon: Icon(Icons.document_scanner_rounded, size: 16),
            label: Text('AI Bill Scanner', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
          ),
        ],
        selected: {_activeSubTab},
        onSelectionChanged: (set) => _setSubTab(set.first),
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return AppThemeService().tabSelectedColor;
            }
            return AppThemeService().inputFillColor;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return AppThemeService().tabSelectedTextColor;
            }
            return AppThemeService().secondaryTextColor;
          }),
        ),
      ),
    );

    return Scaffold(
      backgroundColor: AppThemeService().pageBackgroundColor,
      body: Column(
        children: [
          // Top AI Hub Navigation Banner
          Container(
            padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 16, vertical: 10),
            decoration: BoxDecoration(
              color: AppThemeService().headerBackgroundColor,
              border: Border(bottom: BorderSide(color: AppThemeService().borderColor)),
            ),
            child: isMobile
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(Icons.auto_awesome, color: Color(0xFF2563EB), size: 18),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'AI Intelligence Hub',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: AppThemeService().primaryTextColor,
                                  ),
                                ),
                                Text(
                                  'Copilot • Reorder • Cleaner • Bill Scanner',
                                  style: TextStyle(fontSize: 10, color: AppThemeService().secondaryTextColor),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      segmentedPills,
                    ],
                  )
                : Row(
                    children: [
                      // Branding Badge
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.auto_awesome, color: Color(0xFF2563EB), size: 18),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'AI Intelligence Hub',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: AppThemeService().primaryTextColor,
                            ),
                          ),
                          Text(
                            'Unified Copilot • Stock Reorder • Catalog Cleaner • Bill Scanner',
                            style: TextStyle(fontSize: 10, color: AppThemeService().secondaryTextColor),
                          ),
                        ],
                      ),
                      const Spacer(),
                      segmentedPills,
                    ],
                  ),
          ),

          // Main View (State-Preserving IndexedStack)
          Expanded(
            child: AnimatedBuilder(
              animation: Listenable.merge([
                AppSettingsService().aiEnabledNotifier,
                AppSettingsService().aiCopilotEnabledNotifier,
                AppSettingsService().aiProcurementEnabledNotifier,
                AppSettingsService().aiCatalogCleanerEnabledNotifier,
                AppSettingsService().aiBillScannerEnabledNotifier,
              ]),
              builder: (context, _) {
                final settings = AppSettingsService();
                if (!settings.isAiEnabled) {
                  return _buildAiDisabledPlaceholder(
                    context,
                    isMobile,
                    featureTitle: 'AI Intelligence Suite Paused',
                    featureDesc:
                        'All AI features are turned OFF for this device in Settings to conserve CPU, RAM, and battery.',
                    onEnable: () => settings.setAiEnabled(true),
                  );
                }

                // Check active subtab
                if (_activeSubTab == 0 && !settings.isAiCopilotEnabled) {
                  return _buildAiDisabledPlaceholder(
                    context,
                    isMobile,
                    featureTitle: 'Ask AI Copilot Paused',
                    featureDesc:
                        'Warehouse Copilot chat is turned OFF for this device. Turn it on in Settings to chat with AI.',
                    onEnable: () => settings.setAiCopilotEnabled(true),
                  );
                }
                if (_activeSubTab == 1 && !settings.isAiProcurementEnabled) {
                  return _buildAiDisabledPlaceholder(
                    context,
                    isMobile,
                    featureTitle: 'AI Stock Reorder Paused',
                    featureDesc:
                        'Automated stock run-rate analysis & PO generator are turned OFF for this device.',
                    onEnable: () => settings.setAiProcurementEnabled(true),
                  );
                }
                if (_activeSubTab == 2 && !settings.isAiCatalogCleanerEnabled) {
                  return _buildAiDisabledPlaceholder(
                    context,
                    isMobile,
                    featureTitle: 'AI Catalog Cleaner Paused',
                    featureDesc:
                        'Smart duplicate item detection & catalog cleanup are turned OFF for this device.',
                    onEnable: () => settings.setAiCatalogCleanerEnabled(true),
                  );
                }
                if (_activeSubTab == 3 && !settings.isAiBillScannerEnabled) {
                  return _buildAiDisabledPlaceholder(
                    context,
                    isMobile,
                    featureTitle: 'AI Bill Scanner Paused',
                    featureDesc:
                        'OCR invoice ingestion & item matching are turned OFF for this device.',
                    onEnable: () => settings.setAiBillScannerEnabled(true),
                  );
                }

                return IndexedStack(
                  index: _activeSubTab,
                  children: [
                    AiAssistantScreen(
                      key: const PageStorageKey('ai_subtab_0_assistant'),
                      onNavigate: _handleChildNavigate,
                    ),
                    ProcurementScreen(
                      key: const PageStorageKey('ai_subtab_1_procurement'),
                      onNavigate: _handleChildNavigate,
                    ),
                    CatalogCleanerScreen(
                      key: const PageStorageKey('ai_subtab_2_cleaner'),
                      onNavigate: _handleChildNavigate,
                    ),
                    VendorInvoiceScreen(
                      key: const PageStorageKey('ai_subtab_3_vendor_invoice'),
                      onNavigate: _handleChildNavigate,
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiDisabledPlaceholder(
    BuildContext context,
    bool isMobile, {
    required String featureTitle,
    required String featureDesc,
    required VoidCallback onEnable,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 480),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: AppThemeService().cardBackgroundColor,
            borderRadius: BorderRadius.circular(20),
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
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: const Color(0xFFFF9500).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.bolt_rounded, color: Color(0xFFFF9500), size: 34),
              ),
              const SizedBox(height: 18),
              Text(
                featureTitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppThemeService().primaryTextColor,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                featureDesc,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AppThemeService().secondaryTextColor,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => widget.onNavigate?.call(6),
                    icon: const Icon(Icons.settings_outlined, size: 16),
                    label: const Text('Open Settings'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: onEnable,
                    icon: const Icon(Icons.bolt_rounded, size: 16),
                    label: const Text('Enable on this Device'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 0,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
