import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/app_theme_service.dart';
import '../../services/busy_sql_sync_service.dart';
import '../../services/cloud_account_service.dart';
import '../../services/supabase_config.dart';
import '../../services/supabase_service.dart';
import '../../utils/responsive_layout.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/apple_glass_card.dart';

/// First-run & Re-run Interactive Setup Start Screen:
/// Step 1: Connect Supabase Cloud (with Full Step-by-Step Guide + Copy Setup SQL + Pairing Import)
/// Step 2: Create / Sign In Software User ID & Password (Authorized by Supabase & Remembered per Device)
/// Step 3: Sync Data from BUSY SQL (Windows) / Pull from Cloud (Android & iOS) + Mobile Guide
/// Step 4: Summary, Mobile Pairing Code Export & Launch BusyBridge ERP
class StartupWizardScreen extends StatefulWidget {
  final VoidCallback onCompleted;
  final int initialStep;
  final bool allowCancelToApp;

  const StartupWizardScreen({
    super.key,
    required this.onCompleted,
    this.initialStep = 0,
    this.allowCancelToApp = false,
  });

  @override
  State<StartupWizardScreen> createState() => _StartupWizardScreenState();
}

class _StartupWizardScreenState extends State<StartupWizardScreen> {
  final AppThemeService _theme = AppThemeService();
  final CloudAccountService _accountService = CloudAccountService();
  final BusySqlSyncService _busySync = BusySqlSyncService();

  late int _step;
  bool _isOfflineMode = false;
  bool _isBusy = false;
  String? _statusMessage;
  bool _statusIsError = false;

  // Step 1: Supabase Cloud Connection
  late final TextEditingController _urlCtrl;
  late final TextEditingController _anonKeyCtrl;
  late final TextEditingController _cryptoSeedCtrl;
  late final TextEditingController _pairImportCtrl;

  // Step 2: User ID & Password
  bool _isSignUpMode = true;
  bool _obscurePassword = true;
  late final TextEditingController _displayNameCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _passwordCtrl;

  // Step 3: BUSY SQL Connection & Sync
  late final TextEditingController _sqlServerCtrl;
  late final TextEditingController _sqlDbCtrl;
  late final TextEditingController _sqlUserCtrl;
  late final TextEditingController _sqlPassCtrl;
  bool _enableAutoSync = false;
  int _syncedItemsCount = 0;
  bool _hasSyncedThisWizard = false;

  @override
  void initState() {
    super.initState();
    _step = widget.initialStep.clamp(0, 3);

    _urlCtrl = TextEditingController(
      text: SupabaseConfig.isConfigured ? SupabaseConfig.url : '',
    );
    _anonKeyCtrl = TextEditingController(
      text: SupabaseConfig.isConfigured ? SupabaseConfig.anonKey : '',
    );
    _cryptoSeedCtrl = TextEditingController(
      text: SupabaseConfig.cryptoSeed.isNotEmpty
          ? SupabaseConfig.cryptoSeed
          : SupabaseConfig.generateRandomEncryptionSeed(),
    );
    _pairImportCtrl = TextEditingController();

    final savedAccount = _accountService.currentState;
    _isOfflineMode = !savedAccount.isCloudMode && savedAccount.hasUserAccount;
    _displayNameCtrl = TextEditingController(
      text: savedAccount.displayName.isNotEmpty
          ? savedAccount.displayName
          : (Platform.isWindows ? 'Counter PC' : 'Mobile Handheld'),
    );
    _emailCtrl = TextEditingController(text: savedAccount.email);
    _passwordCtrl = TextEditingController();

    final cfg = _busySync.config;
    final detected = (Platform.isWindows && cfg.server == r'.\SQLEXPRESS')
        ? (BusySqlSyncService.autoDetectLanConfig() ?? cfg)
        : cfg;
    _sqlServerCtrl = TextEditingController(text: detected.server);
    _sqlDbCtrl = TextEditingController(text: detected.database == 'BUSYDATA' ? '' : detected.database);
    _sqlUserCtrl = TextEditingController(text: detected.username);
    _sqlPassCtrl = TextEditingController(text: detected.password);
    _enableAutoSync = cfg.isAutoSyncEnabled;
    _syncedItemsCount = SupabaseService().allItems.length;
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _anonKeyCtrl.dispose();
    _cryptoSeedCtrl.dispose();
    _pairImportCtrl.dispose();
    _displayNameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _sqlServerCtrl.dispose();
    _sqlDbCtrl.dispose();
    _sqlUserCtrl.dispose();
    _sqlPassCtrl.dispose();
    super.dispose();
  }

  void _setStatus(String? message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusMessage = message;
      _statusIsError = isError;
    });
  }

  Future<void> _importPairingCode() async {
    try {
      final parsed = SupabaseConfig.parseMobilePairingBundle(_pairImportCtrl.text);
      setState(() {
        _urlCtrl.text = parsed['url'] ?? '';
        _anonKeyCtrl.text = parsed['anonKey'] ?? '';
        if ((parsed['cryptoSeed'] ?? '').isNotEmpty) {
          _cryptoSeedCtrl.text = parsed['cryptoSeed']!;
        }
        if ((parsed['email'] ?? '').isNotEmpty) {
          _emailCtrl.text = parsed['email']!;
          _isSignUpMode = false; // Likely an existing user linking phone
        }
      });
      _setStatus('Pairing code imported! Click "Save & Connect Supabase" to continue.');
    } catch (e) {
      _setStatus('$e', isError: true);
    }
  }

  Future<void> _handleStep1ConnectCloud() async {
    setState(() {
      _isBusy = true;
      _statusMessage = null;
    });
    try {
      await SupabaseConfig.saveAndInitialize(
        url: _urlCtrl.text,
        anonKey: _anonKeyCtrl.text,
        cryptoSeed: _cryptoSeedCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _isOfflineMode = false;
        _step = 1;
        _statusMessage = 'Connected to Supabase! Next: create or sign in with your User ID.';
        _statusIsError = false;
      });
    } catch (e) {
      _setStatus('$e', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _handleStep1Offline() {
    setState(() {
      _isOfflineMode = true;
      _step = 1;
      _statusMessage = null;
    });
  }

  Future<void> _handleStep2Authorize() async {
    setState(() {
      _isBusy = true;
      _statusMessage = null;
    });
    try {
      if (_isOfflineMode) {
        await _accountService.setOfflineProfile(displayName: _displayNameCtrl.text);
        if (!mounted) return;
        setState(() {
          _step = 2;
          _statusMessage = 'Local profile saved for this device.';
          _statusIsError = false;
        });
        return;
      }

      final result = _isSignUpMode
          ? await _accountService.signUpWithSupabase(
              email: _emailCtrl.text,
              password: _passwordCtrl.text,
              displayName: _displayNameCtrl.text,
            )
          : await _accountService.signInWithSupabase(
              email: _emailCtrl.text,
              password: _passwordCtrl.text,
              displayName: _displayNameCtrl.text,
            );

      if (!mounted) return;
      if (result.requiresEmailConfirmation) {
        setState(() {
          _isSignUpMode = false;
          _statusMessage = result.message;
          _statusIsError = true;
        });
        return;
      }
      if (!result.success) {
        _setStatus(result.message, isError: true);
        return;
      }

      setState(() {
        _step = 2;
        _statusMessage = result.message;
        _statusIsError = false;
      });
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  BusySqlConfig _buildSqlConfigFromFields() {
    return _busySync.config.copyWith(
      server: _sqlServerCtrl.text.trim(),
      database: _sqlDbCtrl.text.trim().isEmpty ? 'BUSYDATA' : _sqlDbCtrl.text.trim(),
      username: _sqlUserCtrl.text.trim().isEmpty ? 'sa' : _sqlUserCtrl.text.trim(),
      password: _sqlPassCtrl.text,
      isAutoSyncEnabled: _enableAutoSync,
    );
  }

  Future<void> _handleStep3SyncNow() async {
    setState(() {
      _isBusy = true;
      _statusMessage = null;
    });

    try {
      if (Platform.isWindows) {
        final cfg = _buildSqlConfigFromFields();
        await _busySync.saveConfig(cfg);
        final summary = await _busySync.runLiveSync(fullSync: true);
        if (!_isOfflineMode && SupabaseConfig.isSdkInitialized) {
          await SupabaseService().reconnectCloud();
        }
        if (!mounted) return;
        setState(() {
          _syncedItemsCount = SupabaseService().allItems.length;
          _hasSyncedThisWizard = summary.success;
          _statusMessage = summary.message;
          _statusIsError = !summary.success;
          if (summary.success) {
            _step = 3;
          }
        });
      } else {
        if (!SupabaseConfig.isSdkInitialized) {
          _setStatus('Supabase is not connected yet. Go back to Step 1.', isError: true);
          return;
        }
        final cloudRes = await SupabaseService().reconnectCloud();
        if (!mounted) return;
        setState(() {
          _syncedItemsCount = SupabaseService().allItems.length;
          _hasSyncedThisWizard = cloudRes.success;
          _statusMessage = cloudRes.message;
          _statusIsError = !cloudRes.success;
          if (cloudRes.success) {
            _step = 3;
          }
        });
      }
    } catch (e) {
      _setStatus('Sync failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _finishAndLaunch() async {
    setState(() => _isBusy = true);
    try {
      await _accountService.completeOnboarding(
        syncedAt: _hasSyncedThisWizard ? DateTime.now() : null,
      );
      if (mounted) widget.onCompleted();
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = ResponsiveLayout.isMobile(context);

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFEDF2F9),
              Color(0xFFE2EBF8),
              Color(0xFFF3F6FC),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(isMobile ? 14 : 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTopHeroHeader(isMobile),
                    const SizedBox(height: 16),
                    _buildStepProgressBar(isMobile),
                    const SizedBox(height: 16),
                    if (_statusMessage != null) ...[
                      _buildStatusBanner(),
                      const SizedBox(height: 14),
                    ],
                    if (_step == 0) _buildStep1Supabase(isMobile),
                    if (_step == 1) _buildStep2Account(isMobile),
                    if (_step == 2) _buildStep3BusySync(isMobile),
                    if (_step == 3) _buildStep4Ready(isMobile),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopHeroHeader(bool isMobile) {
    return Row(
      children: [
        AppBrandLogo.emblem(size: isMobile ? 40 : 48),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Welcome to BusyBridge ERP',
                style: TextStyle(
                  fontSize: isMobile ? 20 : 24,
                  fontWeight: FontWeight.w800,
                  color: _theme.primaryTextColor,
                  letterSpacing: -0.5,
                ),
              ),
              Text(
                'Private Cloud Setup • Personal User ID • First-Time BUSY Data Sync',
                style: TextStyle(fontSize: 12.5, color: _theme.secondaryTextColor),
              ),
            ],
          ),
        ),
        if (widget.allowCancelToApp)
          TextButton.icon(
            onPressed: widget.onCompleted,
            icon: const Icon(Icons.close_rounded, size: 18),
            label: const Text('Close'),
          ),
      ],
    );
  }

  Widget _buildStepProgressBar(bool isMobile) {
    const steps = [
      ('1', 'Supabase Cloud'),
      ('2', 'User ID & Auth'),
      ('3', 'BUSY / Cloud Sync'),
      ('4', 'Start App'),
    ];
    return AppleGlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: List.generate(steps.length, (i) {
          final isActive = i == _step;
          final isDone = i < _step;
          final color = isDone
              ? const Color(0xFF16A34A)
              : (isActive ? const Color(0xFF007AFF) : Colors.grey.shade500);
          return Expanded(
            child: InkWell(
              onTap: i < _step ? () => setState(() => _step = i) : null,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircleAvatar(
                          radius: 11,
                          backgroundColor: color,
                          child: isDone
                              ? const Icon(Icons.check, size: 13, color: Colors.white)
                              : Text(
                                  steps[i].$1,
                                  style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.bold),
                                ),
                        ),
                        if (!isMobile) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              steps[i].$2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
                                color: isActive ? _theme.primaryTextColor : _theme.secondaryTextColor,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (isMobile) ...[
                      const SizedBox(height: 3),
                      Text(
                        steps[i].$2,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, fontWeight: isActive ? FontWeight.bold : FontWeight.w500),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildStatusBanner() {
    final bg = _statusIsError ? const Color(0xFFFEF2F2) : const Color(0xFFF0FDF4);
    final border = _statusIsError ? const Color(0xFFFCA5A5) : const Color(0xFF86EFAC);
    final fg = _statusIsError ? const Color(0xFFB91C1C) : const Color(0xFF166534);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(_statusIsError ? Icons.error_outline : Icons.check_circle_outline, color: fg, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _statusMessage ?? '',
              style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep1Supabase(bool isMobile) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppleGlassCard(
          padding: EdgeInsets.all(isMobile ? 14 : 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Step 1 — Connect Your Own Supabase Cloud',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                'Every user connects their own free Supabase project so all inventory and encrypted party ledgers stay completely private and synced across Windows, Android, and iOS.',
                style: TextStyle(fontSize: 12.5, color: _theme.secondaryTextColor),
              ),
              const SizedBox(height: 14),

              // Quick Pairing Code Import (for phones & 2nd PCs)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  '📱 Already set up on another PC? Paste Mobile Pairing Code',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0284C7)),
                ),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _pairImportCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Paste BB-PAIR-1:... code',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: _importPairingCode,
                        child: const Text('Import'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
              ),

              const SizedBox(height: 6),
              TextField(
                controller: _urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Supabase Project URL *',
                  hintText: 'https://abcdefghijklmno.supabase.co',
                  prefixIcon: Icon(Icons.cloud_outlined),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _anonKeyCtrl,
                decoration: const InputDecoration(
                  labelText: 'Supabase Anon Public Key *',
                  hintText: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...',
                  prefixIcon: Icon(Icons.key_rounded),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _cryptoSeedCtrl,
                decoration: InputDecoration(
                  labelText: 'AES-256 Vault Encryption Passphrase (Keep Secret)',
                  hintText: 'Use the exact same phrase on your Windows PC, Android & iPhone',
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.casino_rounded),
                    tooltip: 'Generate New Strong Passphrase',
                    onPressed: () {
                      setState(() {
                        _cryptoSeedCtrl.text = SupabaseConfig.generateRandomEncryptionSeed();
                      });
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),

              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  OutlinedButton.icon(
                    onPressed: _isBusy ? null : _handleStep1Offline,
                    icon: const Icon(Icons.computer_rounded, size: 17),
                    label: const Text('Skip Cloud (Offline Only)'),
                  ),
                  ElevatedButton.icon(
                    onPressed: _isBusy ? null : _handleStep1ConnectCloud,
                    icon: _isBusy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.arrow_forward_rounded, size: 18),
                    label: const Text('Save & Connect Supabase'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _buildSupabaseHowToCard(),
      ],
    );
  }

  Widget _buildSupabaseHowToCard() {
    return AppleGlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.menu_book_rounded, color: Color(0xFF0284C7), size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Full Step-by-Step Guide: Create Your Free Supabase Database',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                ),
              ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy Setup SQL'),
                onPressed: () {
                  Clipboard.setData(const ClipboardData(text: SupabaseConfig.fullSetupSql));
                  _setStatus('Copied complete Setup SQL! Paste it into Supabase -> SQL Editor -> Run.');
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            '1. Visit https://supabase.com and sign up free -> click "New Project" (pick region Mumbai or nearest).\n'
            '2. Open Project Settings -> API -> copy "Project URL" & "anon public" key and paste them above.\n'
            '3. Click "Copy Setup SQL" above -> open Supabase SQL Editor -> New Query -> Paste -> click RUN.\n'
            '   (This creates your tables, Realtime sync, and strict User ID Row-Level Security.)\n'
            '4. In Authentication -> Providers -> Email: turn OFF "Confirm email" for instant login, or verify via email.',
            style: TextStyle(fontSize: 12.5, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _buildStep2Account(bool isMobile) {
    return AppleGlassCard(
      padding: EdgeInsets.all(isMobile ? 14 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isOfflineMode
                ? 'Step 2 — Create Local Device Profile'
                : 'Step 2 — Create or Sign In Your Supabase User ID',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            _isOfflineMode
                ? 'Offline mode stores data privately on this computer only.'
                : 'Each user creates their own User ID & Password authorized by Supabase. This device remembers your ID next time you open the app.',
            style: TextStyle(fontSize: 12.5, color: _theme.secondaryTextColor),
          ),
          const SizedBox(height: 14),

          if (!_isOfflineMode) ...[
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Create New ID (Sign Up)'), icon: Icon(Icons.person_add_rounded)),
                ButtonSegment(value: false, label: Text('Sign In (Existing ID)'), icon: Icon(Icons.login_rounded)),
              ],
              selected: {_isSignUpMode},
              onSelectionChanged: (s) => setState(() {
                _isSignUpMode = s.first;
                _statusMessage = null;
              }),
            ),
            const SizedBox(height: 14),
          ],

          TextField(
            controller: _displayNameCtrl,
            decoration: const InputDecoration(
              labelText: 'Business / Device Name',
              hintText: 'e.g. Main Billing Counter PC or Owner iPhone',
              prefixIcon: Icon(Icons.storefront_rounded),
            ),
          ),

          if (!_isOfflineMode) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'User ID (Email Address) *',
                hintText: 'owner@yourbusiness.com',
                prefixIcon: Icon(Icons.alternate_email_rounded),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _passwordCtrl,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                labelText: 'Password (min 6 chars) *',
                prefixIcon: const Icon(Icons.password_rounded),
                suffixIcon: IconButton(
                  icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
            ),
          ],

          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              OutlinedButton.icon(
                onPressed: _isBusy ? null : () => setState(() => _step = 0),
                icon: const Icon(Icons.arrow_back_rounded, size: 17),
                label: const Text('Back'),
              ),
              ElevatedButton.icon(
                onPressed: _isBusy ? null : _handleStep2Authorize,
                icon: _isBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.verified_user_rounded, size: 18),
                label: Text(
                  _isOfflineMode
                      ? 'Save Local Profile'
                      : (_isSignUpMode ? 'Create User ID & Authorize' : 'Sign In & Authorize'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStep3BusySync(bool isMobile) {
    final isDesktop = Platform.isWindows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppleGlassCard(
          padding: EdgeInsets.all(isMobile ? 14 : 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isDesktop
                    ? 'Step 3 — First-Time Sync from BUSY Accounting'
                    : 'Step 3 — Pull Live Data from Your Supabase Cloud',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                isDesktop
                    ? 'Read-only WITH (NOLOCK) bridge imports your catalog & party ledgers safely without locking BUSY.'
                    : 'Pull your synced catalog, stock, and AES-256 encrypted party ledgers onto this mobile device.',
                style: TextStyle(fontSize: 12.5, color: _theme.secondaryTextColor),
              ),
              const SizedBox(height: 14),

              if (isDesktop) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _sqlServerCtrl,
                        decoration: const InputDecoration(
                          labelText: 'SQL Server / IP & Instance',
                          hintText: r'e.g. .\SQLEXPRESS or 192.168.1.10\BUSYSQL',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _sqlDbCtrl,
                        decoration: const InputDecoration(
                          labelText: 'BUSY DB Name (blank = auto latest FY)',
                          hintText: 'Auto-detect BusyComp*_db1YYYY',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _sqlUserCtrl,
                        decoration: const InputDecoration(labelText: 'SQL Username (usually sa)'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _sqlPassCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(labelText: 'SQL Password'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto-Sync when new entries are saved in BUSY', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                  value: _enableAutoSync,
                  onChanged: (v) => setState(() => _enableAutoSync = v),
                ),
              ],

              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  OutlinedButton.icon(
                    onPressed: _isBusy ? null : () => setState(() => _step = 1),
                    icon: const Icon(Icons.arrow_back_rounded, size: 17),
                    label: const Text('Back'),
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      TextButton(
                        onPressed: _isBusy ? null : () => setState(() => _step = 3),
                        child: const Text('Skip Sync for Now'),
                      ),
                      ElevatedButton.icon(
                        onPressed: _isBusy ? null : _handleStep3SyncNow,
                        icon: _isBusy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : Icon(isDesktop ? Icons.sync_rounded : Icons.cloud_download_rounded, size: 18),
                        label: Text(isDesktop ? 'Sync Data from BUSY Now' : 'Pull Data from Cloud'),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _buildMobileOnlineGuideCard(),
      ],
    );
  }

  Widget _buildMobileOnlineGuideCard() {
    return AppleGlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.phone_iphone_rounded, color: Color(0xFF059669), size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'How to Make Data Online on Android & iOS Phones',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                ),
              ),
              if (!_isOfflineMode && SupabaseConfig.isConfigured)
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.qr_code_2_rounded, size: 16),
                  label: const Text('Copy Mobile Code'),
                  onPressed: () {
                    final code = SupabaseConfig.exportMobilePairingBundle(
                      email: _accountService.currentState.email,
                    );
                    Clipboard.setData(ClipboardData(text: code));
                    _setStatus('Mobile Pairing Code copied! Paste it in Step 1 on your Android or iPhone.');
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            '1. Run Step 3 on your Windows Counter PC first so BUSY items & ledgers upload encrypted to Supabase.\n'
            '2. Click "Copy Mobile Code" above and send it safely to your Android or iOS device.\n'
            '3. Install BusyBridge ERP on Android (APK) or iOS (IPA via AltStore/Sideloadly + Trust Developer).\n'
            '4. Open BusyBridge on your phone -> Step 1: Paste Pairing Code -> Step 2: Sign in with your SAME User ID & Password -> Step 3: Pull Data.\n'
            '5. Your mobile ledger & stock stay live in real time whenever BUSY syncs on your Windows PC!',
            style: TextStyle(fontSize: 12.5, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _buildStep4Ready(bool isMobile) {
    final account = _accountService.currentState;
    return AppleGlassCard(
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: Color(0xFF16A34A),
                child: Icon(Icons.check_rounded, color: Colors.white, size: 26),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Ready to Launch BusyBridge ERP!',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _summaryRow('Remembered User ID', account.email.isNotEmpty ? '${account.displayName} (${account.email})' : account.displayName),
          _summaryRow('Cloud Mode', account.isCloudMode ? 'Supabase Cloud + AES-256 Encrypted' : 'Offline Local Mode'),
          _summaryRow('Catalog Items Ready', '$_syncedItemsCount item(s)'),
          if (account.isCloudMode && SupabaseConfig.isConfigured) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF0F9FF),
                border: Border.all(color: const Color(0xFF7DD3FC)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Link Android / iOS in 10 seconds: Copy your encrypted pairing code and paste it into Step 1 on your phone.',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy Pairing Code'),
                    onPressed: () {
                      final code = SupabaseConfig.exportMobilePairingBundle(email: account.email);
                      Clipboard.setData(ClipboardData(text: code));
                      _setStatus('Mobile Pairing Code copied to clipboard!');
                    },
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              OutlinedButton.icon(
                onPressed: () => setState(() => _step = 2),
                icon: const Icon(Icons.arrow_back_rounded, size: 17),
                label: const Text('Back to Sync'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                ),
                onPressed: _isBusy ? null : _finishAndLaunch,
                icon: const Icon(Icons.rocket_launch_rounded, size: 19),
                label: const Text('Start BusyBridge ERP'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 160,
            child: Text(label, style: TextStyle(color: _theme.secondaryTextColor, fontWeight: FontWeight.w600, fontSize: 13)),
          ),
          Expanded(
            child: Text(value, style: TextStyle(color: _theme.primaryTextColor, fontWeight: FontWeight.bold, fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
