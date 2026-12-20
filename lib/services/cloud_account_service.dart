import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../utils/app_storage_helper.dart';
import 'supabase_config.dart';
import 'supabase_service.dart';

@immutable
class CloudAccountState {
  final bool setupCompleted;
  final String mode; // 'cloud' or 'offline'
  final String userId;
  final String email;
  final String displayName;
  final String? lastSyncAt;

  const CloudAccountState({
    this.setupCompleted = false,
    this.mode = 'cloud',
    this.userId = '',
    this.email = '',
    this.displayName = '',
    this.lastSyncAt,
  });

  bool get isCloudMode => mode == 'cloud';
  bool get hasUserAccount => userId.isNotEmpty;

  CloudAccountState copyWith({
    bool? setupCompleted,
    String? mode,
    String? userId,
    String? email,
    String? displayName,
    String? lastSyncAt,
  }) {
    return CloudAccountState(
      setupCompleted: setupCompleted ?? this.setupCompleted,
      mode: mode ?? this.mode,
      userId: userId ?? this.userId,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'setupCompleted': setupCompleted,
        'mode': mode,
        'userId': userId,
        'email': email,
        'displayName': displayName,
        'lastSyncAt': lastSyncAt,
      };

  factory CloudAccountState.fromMap(Map<String, dynamic> map) {
    return CloudAccountState(
      setupCompleted: map['setupCompleted'] as bool? ?? false,
      mode: map['mode']?.toString() ?? 'cloud',
      userId: map['userId']?.toString() ?? '',
      email: map['email']?.toString() ?? '',
      displayName: map['displayName']?.toString() ?? '',
      lastSyncAt: map['lastSyncAt']?.toString(),
    );
  }
}

class CloudAuthResult {
  final bool success;
  final bool requiresEmailConfirmation;
  final String message;

  const CloudAuthResult({
    required this.success,
    this.requiresEmailConfirmation = false,
    required this.message,
  });
}

/// Manages per-device User ID authorization via Supabase Auth (or Offline Local ID),
/// persisting the active user on the device across restarts while allowing clean account switching.
class CloudAccountService {
  static final CloudAccountService _instance = CloudAccountService._internal();
  factory CloudAccountService() => _instance;
  CloudAccountService._internal();

  static const String _fileName = 'device_account.json';

  final ValueNotifier<CloudAccountState> stateNotifier =
      ValueNotifier<CloudAccountState>(const CloudAccountState());

  bool _initialized = false;

  CloudAccountState get currentState => stateNotifier.value;
  bool get isSetupCompleted => currentState.setupCompleted;

  @visibleForTesting
  void resetForTesting() {
    _initialized = false;
    stateNotifier.value = const CloudAccountState();
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final file = await AppStorageHelper.getDataFile(_fileName);
      if (await file.exists()) {
        final raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          var loaded = CloudAccountState.fromMap(jsonDecode(raw) as Map<String, dynamic>);

          // Keep saved account in sync with live Supabase Auth session when available
          if (SupabaseConfig.isSdkInitialized) {
            final currentUser = Supabase.instance.client.auth.currentUser;
            if (currentUser != null) {
              loaded = loaded.copyWith(
                userId: currentUser.id,
                email: currentUser.email ?? loaded.email,
              );
            }
          }
          stateNotifier.value = loaded;
        }
      }
    } catch (e) {
      debugPrint('CloudAccountService init notice: $e');
    }
  }

  Future<CloudAuthResult> signUpWithSupabase({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanName = displayName.trim().isNotEmpty ? displayName.trim() : cleanEmail.split('@').first;
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      return const CloudAuthResult(success: false, message: 'Enter a valid email address as your User ID.');
    }
    if (password.length < 6) {
      return const CloudAuthResult(success: false, message: 'Password must be at least 6 characters.');
    }
    if (!SupabaseConfig.isSdkInitialized) {
      return const CloudAuthResult(success: false, message: 'Please connect Supabase in Step 1 first.');
    }

    try {
      final res = await Supabase.instance.client.auth.signUp(
        email: cleanEmail,
        password: password,
        data: {'display_name': cleanName},
      );
      final user = res.user;
      if (user == null) {
        return const CloudAuthResult(
          success: false,
          message: 'Supabase did not create the account. Check your Email Auth provider settings.',
        );
      }

      final next = currentState.copyWith(
        mode: 'cloud',
        userId: user.id,
        email: cleanEmail,
        displayName: cleanName,
      );
      await _saveState(next);

      if (res.session == null) {
        return const CloudAuthResult(
          success: false,
          requiresEmailConfirmation: true,
          message:
              'User ID created! Check your email inbox to confirm it (or turn OFF "Confirm email" in Supabase -> Authentication -> Providers -> Email), then click Sign In.',
        );
      }

      return CloudAuthResult(
        success: true,
        message: 'Authorized and signed in as $cleanEmail',
      );
    } catch (e) {
      return CloudAuthResult(success: false, message: 'Sign-up error: $e');
    }
  }

  Future<CloudAuthResult> signInWithSupabase({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty || password.isEmpty) {
      return const CloudAuthResult(success: false, message: 'Enter both Email User ID and Password.');
    }
    if (!SupabaseConfig.isSdkInitialized) {
      return const CloudAuthResult(success: false, message: 'Please connect Supabase in Step 1 first.');
    }

    try {
      final res = await Supabase.instance.client.auth.signInWithPassword(
        email: cleanEmail,
        password: password,
      );
      final user = res.user;
      if (user == null) {
        return const CloudAuthResult(success: false, message: 'Invalid login credentials.');
      }

      final resolvedName = (displayName?.trim().isNotEmpty == true)
          ? displayName!.trim()
          : (user.userMetadata?['display_name']?.toString().trim().isNotEmpty == true
              ? user.userMetadata!['display_name'].toString().trim()
              : cleanEmail.split('@').first);

      final next = currentState.copyWith(
        mode: 'cloud',
        userId: user.id,
        email: cleanEmail,
        displayName: resolvedName,
      );
      await _saveState(next);

      return CloudAuthResult(
        success: true,
        message: 'Authorized & remembered on this device as $cleanEmail',
      );
    } catch (e) {
      return CloudAuthResult(success: false, message: 'Sign-in failed: $e');
    }
  }

  Future<void> setOfflineProfile({required String displayName}) async {
    final cleanName = displayName.trim().isNotEmpty ? displayName.trim() : 'Local Counter PC';
    final rng = Random.secure();
    final localUid = 'local_${List.generate(8, (_) => rng.nextInt(16).toRadixString(16)).join()}';
    await _saveState(
      CloudAccountState(
        setupCompleted: currentState.setupCompleted,
        mode: 'offline',
        userId: currentState.userId.isNotEmpty ? currentState.userId : localUid,
        email: 'offline@local.device',
        displayName: cleanName,
        lastSyncAt: currentState.lastSyncAt,
      ),
    );
  }

  Future<void> completeOnboarding({DateTime? syncedAt}) async {
    await _saveState(
      currentState.copyWith(
        setupCompleted: true,
        lastSyncAt: syncedAt?.toIso8601String() ?? currentState.lastSyncAt,
      ),
    );
  }

  Future<void> reopenSetupWizard() async {
    await _saveState(currentState.copyWith(setupCompleted: false));
  }

  /// Signs out the current User ID and optionally clears local device caches so
  /// a different user starts fresh with their own Supabase account.
  Future<void> signOutAndSwitchUser({bool clearLocalData = true}) async {
    if (SupabaseConfig.isSdkInitialized) {
      try {
        await Supabase.instance.client.auth.signOut();
      } catch (_) {}
    }

    if (clearLocalData) {
      await SupabaseService().clearInMemoryForAccountSwitch();
      try {
        final dir = await AppStorageHelper.getDataDirectory();
        if (await dir.exists()) {
          await for (final entity in dir.list()) {
            if (entity is File) {
              final name = entity.path.split(Platform.pathSeparator).last;
              if (name.startsWith('local_') ||
                  name.startsWith('party_cache_') ||
                  name == 'parties_list_cache.json' ||
                  name == 'ledger_backfill_progress.json' ||
                  name == 'dismissed_duplicates.json' ||
                  name == 'busy_reconciliations.json') {
                await entity.delete();
              }
            }
          }
        }
      } catch (e) {
        debugPrint('Cache clear notice during switch user: $e');
      }
    }

    await _saveState(const CloudAccountState(setupCompleted: false));
  }

  Future<void> _saveState(CloudAccountState state) async {
    stateNotifier.value = state;
    try {
      final file = await AppStorageHelper.getDataFile(_fileName);
      await file.writeAsString(jsonEncode(state.toMap()), flush: true);
    } catch (e) {
      debugPrint('CloudAccountService save notice: $e');
    }
  }
}
