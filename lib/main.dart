import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tray_manager/tray_manager.dart' hide Image;
import 'package:tray_manager/tray_manager.dart' as tray_api show Image;
import 'package:window_manager/window_manager.dart';

import 'screens/home_shell.dart';
import 'screens/onboarding/startup_wizard_screen.dart';
import 'services/supabase_service.dart';
import 'services/supabase_config.dart';
import 'services/cloud_account_service.dart';
import 'services/busy_sql_sync_service.dart';
import 'services/auth_security_service.dart';
import 'services/app_theme_service.dart';
import 'services/app_settings_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (FlutterErrorDetails details) {
    final msg = details.exceptionAsString();
    if (msg.contains('raw_keyboard.dart') ||
        msg.contains('RawKeyDownEvent') ||
        msg.contains('_keysPressed.isNotEmpty')) {
      // Suppress benign Windows WM_SYSKEYDOWN Alt modifier platform assertion
      return;
    }
    FlutterError.presentError(details);
  };
  if (Platform.isWindows) {
    await windowManager.ensureInitialized();
    await windowManager.setPreventClose(true); // Keep app alive in release mode
    windowManager.waitUntilReadyToShow(null, () async {
      if (Platform.executableArguments.contains('--background')) {
        await windowManager.hide();
      } else {
        await windowManager.show();
        await windowManager.focus();
      }
    });
  }
  await SupabaseConfig.loadSavedConfig();
  try {
    await SupabaseConfig.initializeIfConfigured();
  } catch (e) {
    debugPrint("Supabase Initialization Warning: $e");
  }
  await CloudAccountService().init(); // Remember per-device authorized User ID
  await SupabaseService().init(); // Properly await initialization
  await AuthSecurityService().init(); // Initialize Role & Security Permissions
  await AppThemeService().init(); // Initialize unified Modern Apple Glass theme
  await AppSettingsService().init(); // Initialize Device Settings & AI Toggle

  // On Desktop (Windows), initialize BUSY SQL background sync service & ensure Windows auto-start
  if (Platform.isWindows) {
    final busySync = BusySqlSyncService();
    try {
      await busySync.loadConfig();
    } catch (e) {
      debugPrint("BusySqlSyncService background init warning: $e");
    }
  }

  runApp(const BusyBridgeApp());
}

class BusyBridgeApp extends StatefulWidget {
  const BusyBridgeApp({super.key});

  @override
  State<BusyBridgeApp> createState() => _BusyBridgeAppState();
}

class _BusyBridgeAppState extends State<BusyBridgeApp>
    with WindowListener {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  bool _isHandlingClose = false;
  TrayIcon? _trayIcon;
  Menu? _trayMenu;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) {
      windowManager.addListener(this);
      unawaited(_initializeWindowsTray());
    }
  }

  Future<void> _initializeWindowsTray() async {
    try {
      if (!TrayManager.instance.isSupported()) {
        throw StateError(
          'System tray is not supported on this Windows installation.',
        );
      }
      final trayIcon = TrayIcon.create();
      if (trayIcon == null) {
        throw StateError('Unable to create the Windows tray icon.');
      }
      _trayIcon = trayIcon;
      tray_api.Image? iconImage = ImageAsset.fromAsset('assets/images/logo_emblem.png');
      if (iconImage == null) {
        final candidates = [
          'assets/images/logo_emblem.png',
          'windows/runner/resources/app_icon.ico',
        ];
        for (final c in candidates) {
          final f = File(c);
          if (f.existsSync()) {
            iconImage = tray_api.Image.fromFile(f.absolute.path);
            break;
          }
        }
      }
      if (iconImage != null) {
        trayIcon.icon = iconImage;
      }
      trayIcon.setTooltip('BusyBridge ERP (Running in Background)');
      trayIcon.addListener((event) {
        if (event is TrayIconClickedEvent || event is TrayIconDoubleClickedEvent) {
          unawaited(_showWindow());
        }
      });

      final menu = Menu.create();
      if (menu == null) {
        throw StateError('Unable to create the Windows tray menu.');
      }
      _trayMenu = menu;
      final openItem = MenuItem.createWithLabelAndType(
        'Open BusyBridge ERP',
        MenuItemType.normal,
      );
      if (openItem != null) {
        openItem.addListener((event) {
          if (event is MenuItemClickedEvent) unawaited(_showWindow());
        });
        menu.addItem(openItem);
      }
      menu.addSeparator();

      final syncItem = MenuItem.createWithLabelAndType(
        'Sync BUSY Data Now',
        MenuItemType.normal,
      );
      if (syncItem != null) {
        syncItem.addListener((event) {
          if (event is MenuItemClickedEvent) {
            unawaited(BusySqlSyncService().runLiveSync());
          }
        });
        menu.addItem(syncItem);
      }
      menu.addSeparator();

      final quitItem = MenuItem.createWithLabelAndType(
        'Quit BusyBridge ERP (Close Completely)',
        MenuItemType.normal,
      );
      if (quitItem != null) {
        quitItem.addListener((event) {
          if (event is MenuItemClickedEvent) unawaited(_quit());
        });
        menu.addItem(quitItem);
      }
      trayIcon.setContextMenu(menu);
      trayIcon.setVisible(true);
      if (Platform.executableArguments.contains('--background')) {
        await windowManager.hide();
      } else {
        await windowManager.show();
        await windowManager.focus();
      }
    } catch (error, stackTrace) {
      debugPrint('Could not initialize Windows tray icon: $error\n$stackTrace');
    }
  }

  @override
  void onWindowClose() {
    if (_isHandlingClose) return;
    unawaited(_handleWindowClose());
  }

  Future<void> _handleWindowClose() async {
    final context = _navigatorKey.currentContext;
    if (context == null) return;
    _isHandlingClose = true;
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Close BusyBridge ERP?'),
        content: const Text(
          'You can hide the app in the notification area and keep BUSY background sync running, or quit completely.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'cancel'),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, 'hide'),
            child: const Text('Hide to tray'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'quit'),
            child: const Text('Quit'),
          ),
        ],
      ),
    );
    try {
      if (choice == 'hide') {
        await windowManager.hide();
      } else if (choice == 'quit') {
        await _quit();
      }
    } finally {
      _isHandlingClose = false;
    }
  }

  Future<void> _showWindow() async {
    await windowManager.show();
    await windowManager.restore();
    await windowManager.focus();
  }

  Future<void> _quit() async {
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  @override
  void dispose() {
    if (Platform.isWindows) {
      windowManager.removeListener(this);
      _trayIcon?.setVisible(false);
      _trayIcon?.dispose();
      _trayMenu?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CloudAccountState>(
      valueListenable: CloudAccountService().stateNotifier,
      builder: (context, account, _) {
        return MaterialApp(
          navigatorKey: _navigatorKey,
          title: 'BusyBridge ERP',
          debugShowCheckedModeBanner: false,
          theme: AppThemeService().currentTheme,
          home: account.setupCompleted
              ? const HomeShell()
              : StartupWizardScreen(
                  onCompleted: () {},
                ),
        );
      },
    );
  }
}

/// A lightweight bottom underline shape border for AppBars that uses
/// direct line drawing and completely avoids Flutter's borders.dart JIT compiler crash.
class UnderlineShapeBorder extends ShapeBorder {
  final BorderSide side;

  const UnderlineShapeBorder({
    this.side = const BorderSide(color: Color(0xFFE2E8F0), width: 1),
  });

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.only(bottom: side.width);

  @override
  ShapeBorder scale(double t) => UnderlineShapeBorder(side: side.scale(t));

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width == 0.0) return;
    final paint = Paint()
      ..color = side.color
      ..strokeWidth = side.width
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      Offset(rect.left, rect.bottom),
      Offset(rect.right, rect.bottom),
      paint,
    );
  }
}
