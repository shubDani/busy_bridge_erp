import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../models/label_sheet_preset.dart';
import '../utils/secret_code_helper.dart';

/// Service managing device-level app preferences:
/// - Master AI Toggle (turn all AI features on/off for this device)
/// - Device AI Scope: All AI features OR Few (Essential low-power features only)
/// - Low-Power Performance Mode
class AppSettingsService {
  static final AppSettingsService _instance = AppSettingsService._internal();
  factory AppSettingsService() => _instance;
  AppSettingsService._internal();

  // 1. Master Switch: controls whether AI features run on this device
  final ValueNotifier<bool> aiEnabledNotifier = ValueNotifier<bool>(true);

  // 2. Device Scope: false = All AI features, true = Few (Essential only)
  final ValueNotifier<bool> isFewModeNotifier = ValueNotifier<bool>(false);

  // Granular switches (managed automatically by Master Switch & Scope)
  final ValueNotifier<bool> aiRadarEnabledNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> aiCopilotEnabledNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> aiProcurementEnabledNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> aiCatalogCleanerEnabledNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> aiBillScannerEnabledNotifier = ValueNotifier<bool>(true);

  // 3. Performance / Battery saving mode
  final ValueNotifier<bool> lowPowerModeNotifier = ValueNotifier<bool>(false);

  // 4. In-App Updates auto-check on startup
  final ValueNotifier<bool> autoCheckUpdatesNotifier = ValueNotifier<bool>(true);

  // 5. Default Sticker Sheet & Printer Configuration (persists across restarts)
  final ValueNotifier<String> defaultLabelSheetIdNotifier = ValueNotifier<String>(LabelSheetPresets.st21Id);
  final ValueNotifier<LabelPrinterType> defaultLabelPrinterTypeNotifier =
      ValueNotifier<LabelPrinterType>(LabelPrinterType.laserInkjet);
  final ValueNotifier<String> defaultLabelPrinterNameNotifier = ValueNotifier<String>('');
  final ValueNotifier<double?> defaultLabelTopMarginNotifier = ValueNotifier<double?>(null);
  final ValueNotifier<double?> defaultLabelLeftMarginNotifier = ValueNotifier<double?>(null);
  final ValueNotifier<bool> defaultLabelCutBordersNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<LabelSheetPreset?> customLabelSheetNotifier = ValueNotifier<LabelSheetPreset?>(null);

  // 6. Default Secret Code Rule / Custom Code (defaults to random 4-digit code)
  final ValueNotifier<SecretCodeConfig> defaultSecretCodeConfigNotifier =
      ValueNotifier<SecretCodeConfig>(SecretCodeConfig.defaultConfig);

  File? _configFileOverride;

  // Effective status getters (respects master switch)
  bool get isAiEnabled => aiEnabledNotifier.value;
  bool get isFewMode => isFewModeNotifier.value;
  bool get isAiRadarEnabled => isAiEnabled && aiRadarEnabledNotifier.value;
  bool get isAiCopilotEnabled => isAiEnabled && aiCopilotEnabledNotifier.value;
  bool get isAiProcurementEnabled => isAiEnabled && aiProcurementEnabledNotifier.value;
  bool get isAiCatalogCleanerEnabled => isAiEnabled && aiCatalogCleanerEnabledNotifier.value;
  bool get isAiBillScannerEnabled => isAiEnabled && aiBillScannerEnabledNotifier.value;
  bool get isLowPowerMode => lowPowerModeNotifier.value;
  bool get isAutoCheckUpdates => autoCheckUpdatesNotifier.value;

  LabelSheetPreset get defaultLabelSheet => LabelSheetPresets.byId(
        defaultLabelSheetIdNotifier.value,
        customOverride: customLabelSheetNotifier.value,
      );
  LabelPrinterType get defaultLabelPrinterType => defaultLabelPrinterTypeNotifier.value;
  String get defaultLabelPrinterName => defaultLabelPrinterNameNotifier.value;
  double get defaultLabelTopMargin =>
      defaultLabelTopMarginNotifier.value ?? defaultLabelSheet.defaultTopMarginMm;
  double get defaultLabelLeftMargin =>
      defaultLabelLeftMarginNotifier.value ?? defaultLabelSheet.defaultLeftMarginMm;
  bool get defaultLabelCutBorders => defaultLabelCutBordersNotifier.value;
  SecretCodeConfig get defaultSecretCodeConfig => defaultSecretCodeConfigNotifier.value;

  /// Generates a new secret code according to the saved rule (random by default).
  String generateDefaultSecretCode() => defaultSecretCodeConfigNotifier.value.generate();

  @visibleForTesting
  void setConfigFileForTesting(File? file) {
    _configFileOverride = file;
    _initialized = false;
  }

  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final file = await _getConfigFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        aiEnabledNotifier.value = map['aiEnabled'] as bool? ?? true;
        isFewModeNotifier.value = map['isFewMode'] as bool? ?? false;
        aiRadarEnabledNotifier.value = map['aiRadarEnabled'] as bool? ?? !isFewModeNotifier.value;
        aiCopilotEnabledNotifier.value = map['aiCopilotEnabled'] as bool? ?? true;
        aiProcurementEnabledNotifier.value = map['aiProcurementEnabled'] as bool? ?? true;
        aiCatalogCleanerEnabledNotifier.value = map['aiCatalogCleanerEnabled'] as bool? ?? !isFewModeNotifier.value;
        aiBillScannerEnabledNotifier.value = map['aiBillScannerEnabled'] as bool? ?? !isFewModeNotifier.value;
        lowPowerModeNotifier.value = map['lowPowerMode'] as bool? ?? false;
        autoCheckUpdatesNotifier.value = map['autoCheckUpdates'] as bool? ?? true;

        final customRaw = map['customLabelSheet'];
        if (customRaw is Map<String, dynamic>) {
          customLabelSheetNotifier.value = LabelSheetPreset.fromMap(customRaw);
        } else if (customRaw is Map) {
          customLabelSheetNotifier.value = LabelSheetPreset.fromMap(Map<String, dynamic>.from(customRaw));
        }

        final savedSheetId = map['defaultLabelSheetId']?.toString();
        if (savedSheetId != null && savedSheetId.isNotEmpty) {
          defaultLabelSheetIdNotifier.value = savedSheetId;
        }
        defaultLabelPrinterTypeNotifier.value =
            LabelPrinterTypeX.fromId(map['defaultLabelPrinterType']?.toString());
        defaultLabelPrinterNameNotifier.value = map['defaultLabelPrinterName']?.toString() ?? '';
        defaultLabelTopMarginNotifier.value = (map['defaultLabelTopMarginMm'] as num?)?.toDouble();
        defaultLabelLeftMarginNotifier.value = (map['defaultLabelLeftMarginMm'] as num?)?.toDouble();
        defaultLabelCutBordersNotifier.value = map['defaultLabelCutBorders'] as bool? ?? false;

        final secretRaw = map['secretCodeConfig'];
        if (secretRaw is Map<String, dynamic>) {
          defaultSecretCodeConfigNotifier.value = SecretCodeConfig.fromMap(secretRaw);
        } else if (secretRaw is Map) {
          defaultSecretCodeConfigNotifier.value =
              SecretCodeConfig.fromMap(Map<String, dynamic>.from(secretRaw));
        }
      }
    } catch (e) {
      debugPrint('AppSettingsService init notice: $e');
    }
  }

  Future<void> setAiEnabled(bool enabled) async {
    aiEnabledNotifier.value = enabled;
    await _saveConfig();
  }

  Future<void> setAiDeviceMode(bool few) async {
    isFewModeNotifier.value = few;
    if (few) {
      // Few (Essential) mode: Copilot & Reorder on, heavy Vision OCR & Radar & Cleaner off
      aiCopilotEnabledNotifier.value = true;
      aiProcurementEnabledNotifier.value = true;
      aiRadarEnabledNotifier.value = false;
      aiCatalogCleanerEnabledNotifier.value = false;
      aiBillScannerEnabledNotifier.value = false;
    } else {
      // All AI features on
      aiCopilotEnabledNotifier.value = true;
      aiProcurementEnabledNotifier.value = true;
      aiRadarEnabledNotifier.value = true;
      aiCatalogCleanerEnabledNotifier.value = true;
      aiBillScannerEnabledNotifier.value = true;
    }
    await _saveConfig();
  }

  Future<void> setAiRadarEnabled(bool enabled) async {
    aiRadarEnabledNotifier.value = enabled;
    await _saveConfig();
  }

  Future<void> setAiCopilotEnabled(bool enabled) async {
    aiCopilotEnabledNotifier.value = enabled;
    await _saveConfig();
  }

  Future<void> setAiProcurementEnabled(bool enabled) async {
    aiProcurementEnabledNotifier.value = enabled;
    await _saveConfig();
  }

  Future<void> setAiCatalogCleanerEnabled(bool enabled) async {
    aiCatalogCleanerEnabledNotifier.value = enabled;
    await _saveConfig();
  }

  Future<void> setAiBillScannerEnabled(bool enabled) async {
    aiBillScannerEnabledNotifier.value = enabled;
    await _saveConfig();
  }

  Future<void> setLowPowerMode(bool enabled) async {
    lowPowerModeNotifier.value = enabled;
    await _saveConfig();
  }

  Future<void> setAutoCheckUpdates(bool enabled) async {
    autoCheckUpdatesNotifier.value = enabled;
    await _saveConfig();
  }

  /// Persists the user's preferred default sticker sheet, printer mode/device, margins & cut guides.
  Future<void> setLabelDefaults({
    required String sheetId,
    required LabelPrinterType printerType,
    String printerName = '',
    double? topMarginMm,
    double? leftMarginMm,
    bool showCutBorders = false,
    LabelSheetPreset? customSheet,
  }) async {
    if (customSheet != null) {
      customLabelSheetNotifier.value = customSheet.copyWith(
        id: LabelSheetPresets.customId,
        category: LabelSheetCategory.custom,
      );
    }
    defaultLabelSheetIdNotifier.value = sheetId;
    defaultLabelPrinterTypeNotifier.value = printerType;
    defaultLabelPrinterNameNotifier.value = printerName;
    defaultLabelTopMarginNotifier.value = topMarginMm;
    defaultLabelLeftMarginNotifier.value = leftMarginMm;
    defaultLabelCutBordersNotifier.value = showCutBorders;
    await _saveConfig();
  }

  /// Persists the user's custom secret code rule (or random generator setting) for next launch.
  Future<void> setSecretCodeConfig(SecretCodeConfig config) async {
    defaultSecretCodeConfigNotifier.value = config;
    await _saveConfig();
  }

  Future<void> _saveConfig() async {
    try {
      final file = await _getConfigFile();
      final map = {
        'aiEnabled': aiEnabledNotifier.value,
        'isFewMode': isFewModeNotifier.value,
        'aiRadarEnabled': aiRadarEnabledNotifier.value,
        'aiCopilotEnabled': aiCopilotEnabledNotifier.value,
        'aiProcurementEnabled': aiProcurementEnabledNotifier.value,
        'aiCatalogCleanerEnabled': aiCatalogCleanerEnabledNotifier.value,
        'aiBillScannerEnabled': aiBillScannerEnabledNotifier.value,
        'lowPowerMode': lowPowerModeNotifier.value,
        'autoCheckUpdates': autoCheckUpdatesNotifier.value,
        'defaultLabelSheetId': defaultLabelSheetIdNotifier.value,
        'defaultLabelPrinterType': defaultLabelPrinterTypeNotifier.value.id,
        'defaultLabelPrinterName': defaultLabelPrinterNameNotifier.value,
        'defaultLabelTopMarginMm': defaultLabelTopMarginNotifier.value,
        'defaultLabelLeftMarginMm': defaultLabelLeftMarginNotifier.value,
        'defaultLabelCutBorders': defaultLabelCutBordersNotifier.value,
        if (customLabelSheetNotifier.value != null)
          'customLabelSheet': customLabelSheetNotifier.value!.toMap(),
        'secretCodeConfig': defaultSecretCodeConfigNotifier.value.toMap(),
        'updatedAt': DateTime.now().toIso8601String(),
      };
      await file.writeAsString(jsonEncode(map));
    } catch (e) {
      debugPrint('AppSettingsService save notice: $e');
    }
  }

  Future<File> _getConfigFile() async {
    if (_configFileOverride != null) return _configFileOverride!;
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/app_settings.json');
    } catch (_) {
      return File('app_settings.json');
    }
  }
}
