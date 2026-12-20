import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// Centralized configuration and lifecycle manager for Google Gemini AI.
/// Provides access to Gemini 1.5 Flash for:
/// 1. Vision OCR in Vendor Invoice / Challan Intake
/// 2. Generative Natural Language Summaries in Ask My Warehouse
class GeminiConfig {
  /// OPTIONAL: Paste your Gemini API key here for permanent code-level fallback.
  /// Example: static const String hardcodedApiKey = 'AIzaSy...';
  static const String hardcodedApiKey = '';

  static String _cachedApiKey = '';

  /// Fetches the active Gemini API key from memory, hardcoded constant,
  /// dart-define, OS environment, or local persistent storage.
  static Future<String> getApiKey() async {
    if (_cachedApiKey.trim().isNotEmpty) {
      return _cachedApiKey.trim();
    }

    // 1. Hardcoded constant fallback
    if (hardcodedApiKey.trim().isNotEmpty) {
      _cachedApiKey = hardcodedApiKey.trim();
      return _cachedApiKey;
    }

    // 2. Compile-time --dart-define=GEMINI_API_KEY=...
    const dartDefineKey = String.fromEnvironment('GEMINI_API_KEY');
    if (dartDefineKey.trim().isNotEmpty) {
      _cachedApiKey = dartDefineKey.trim();
      return _cachedApiKey;
    }

    // 3. Desktop / Shell Environment Variable
    try {
      final envKey = Platform.environment['GEMINI_API_KEY'];
      if (envKey != null && envKey.trim().isNotEmpty) {
        _cachedApiKey = envKey.trim();
        return _cachedApiKey;
      }
    } catch (_) {}

    // 4. Local App Documents File
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/gemini_api_key.txt');
      if (await file.exists()) {
        final key = (await file.readAsString()).trim();
        if (key.isNotEmpty) {
          _cachedApiKey = key;
          return _cachedApiKey;
        }
      }
    } catch (_) {}

    return '';
  }

  /// Persists API key to local storage and updates in-memory cache
  static Future<bool> saveApiKey(String key) async {
    final clean = key.trim();
    _cachedApiKey = clean;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/gemini_api_key.txt');
      if (clean.isEmpty) {
        if (await file.exists()) {
          await file.delete();
        }
      } else {
        await file.writeAsString(clean);
      }
      return true;
    } catch (e) {
      debugPrint('Failed to save Gemini API key: $e');
      return false;
    }
  }

  /// Clears stored key
  static Future<void> clearApiKey() async {
    _cachedApiKey = '';
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/gemini_api_key.txt');
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  /// Validates format of standard Google AI Studio API key
  static bool isValidKeyFormat(String key) {
    final k = key.trim();
    return k.startsWith('AIzaSy') && k.length >= 35;
  }

  /// Tests connectivity to Google Gemini 1.5 Flash API with the provided key
  static Future<Map<String, dynamic>> testConnection(String apiKey) async {
    final cleanKey = apiKey.trim();
    if (cleanKey.isEmpty) {
      return {'success': false, 'message': 'API Key cannot be empty.'};
    }

    final client = HttpClient();
    try {
      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=$cleanKey',
      );

      final request = await client.postUrl(url);
      request.headers.set('Content-Type', 'application/json');
      request.write(jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': 'Ping! Respond with the word "PONG".'}
            ]
          }
        ]
      }));

      final response = await request.close();
      final respBody = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        return {
          'success': true,
          'message': 'Connected successfully! Gemini 1.5 Flash is ready for Vision OCR & Warehouse AI.',
        };
      } else {
        String errDetail = 'HTTP ${response.statusCode}';
        try {
          final errJson = jsonDecode(respBody);
          if (errJson['error']?['message'] != null) {
            errDetail = errJson['error']['message'];
          }
        } catch (_) {}
        return {
          'success': false,
          'message': 'Google AI Error: $errDetail',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Network Connection Error: $e',
      };
    } finally {
      client.close();
    }
  }

  /// Displays the official, enterprise Gemini Configuration Modal
  static Future<void> showConfigDialog(BuildContext context, {VoidCallback? onSaved}) async {
    final currentKey = await getApiKey();
    if (!context.mounted) return;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _GeminiConfigDialog(initialKey: currentKey, onSaved: onSaved),
    );
  }
}

class _GeminiConfigDialog extends StatefulWidget {
  final String initialKey;
  final VoidCallback? onSaved;

  const _GeminiConfigDialog({required this.initialKey, this.onSaved});

  @override
  State<_GeminiConfigDialog> createState() => _GeminiConfigDialogState();
}

class _GeminiConfigDialogState extends State<_GeminiConfigDialog> {
  late final TextEditingController _keyController;
  bool _obscureText = true;
  bool _isTesting = false;
  bool _isSaving = false;
  String? _statusMessage;
  bool? _isSuccess;

  @override
  void initState() {
    super.initState();
    _keyController = TextEditingController(text: widget.initialKey);
  }

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _openAiStudio() async {
    final uri = Uri.parse('https://aistudio.google.com/app/apikey');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      await Clipboard.setData(const ClipboardData(text: 'https://aistudio.google.com/app/apikey'));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Link copied to clipboard: https://aistudio.google.com/app/apikey'),
            backgroundColor: Color(0xFF2563EB),
          ),
        );
      }
    }
  }

  Future<void> _testAndSave() async {
    final key = _keyController.text.trim();
    if (key.isEmpty) {
      setState(() {
        _statusMessage = 'Please enter or paste your Gemini API Key.';
        _isSuccess = false;
      });
      return;
    }

    setState(() {
      _isTesting = true;
      _statusMessage = 'Connecting to Google Gemini 1.5 Flash...';
      _isSuccess = null;
    });

    final testResult = await GeminiConfig.testConnection(key);

    if (!mounted) return;

    if (testResult['success'] == true) {
      setState(() {
        _isTesting = false;
        _isSaving = true;
        _statusMessage = testResult['message'];
        _isSuccess = true;
      });

      await GeminiConfig.saveApiKey(key);
      widget.onSaved?.call();

      if (!mounted) return;
      setState(() => _isSaving = false);

      await Future.delayed(const Duration(milliseconds: 700));
      if (mounted) Navigator.of(context).pop();
    } else {
      setState(() {
        _isTesting = false;
        _statusMessage = testResult['message'];
        _isSuccess = false;
      });
    }
  }

  Future<void> _clearKey() async {
    await GeminiConfig.clearApiKey();
    _keyController.clear();
    widget.onSaved?.call();
    setState(() {
      _statusMessage = 'Gemini API Key removed. Local AI parser will be used.';
      _isSuccess = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF2563EB), Color(0xFF7C3AED)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.auto_awesome, color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Google Gemini AI Setup',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                        ),
                        Text(
                          'Powers Bill/Challan Vision OCR & Conversational Warehouse Intelligence',
                          style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Color(0xFF94A3B8)),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Step by Step Instruction Card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.info_outline, size: 16, color: Color(0xFF2563EB)),
                        SizedBox(width: 6),
                        Text(
                          'How to get your Free Gemini API Key (30 Seconds):',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _buildStepRow(1, 'Click the button below to visit Google AI Studio (Free, no credit card required).'),
                    _buildStepRow(2, 'Sign in with your Google account and click "Create API key in new project".'),
                    _buildStepRow(3, 'Copy the generated key (starts with "AIzaSy...") and paste it below.'),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text('Open Google AI Studio (aistudio.google.com/app/apikey)'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF2563EB),
                          side: const BorderSide(color: Color(0xFF93C5FD)),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: _openAiStudio,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Key Input Field
              TextField(
                controller: _keyController,
                obscureText: _obscureText,
                style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
                decoration: InputDecoration(
                  labelText: 'Gemini API Key',
                  hintText: 'AIzaSy...',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  prefixIcon: const Icon(Icons.key, color: Color(0xFF64748B), size: 20),
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(
                          _obscureText ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                          size: 18,
                          color: const Color(0xFF64748B),
                        ),
                        onPressed: () => setState(() => _obscureText = !_obscureText),
                        tooltip: _obscureText ? 'Show key' : 'Hide key',
                      ),
                      if (_keyController.text.isNotEmpty)
                        IconButton(
                          icon: const Icon(Icons.clear, size: 18, color: Color(0xFF94A3B8)),
                          onPressed: () => setState(() => _keyController.clear()),
                          tooltip: 'Clear',
                        ),
                    ],
                  ),
                ),
                onChanged: (_) => setState(() => _statusMessage = null),
              ),

              // Status / Validation message
              if (_statusMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: _isSuccess == true
                        ? const Color(0xFFECFDF5)
                        : _isSuccess == false
                            ? const Color(0xFFFEF2F2)
                            : const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _isSuccess == true
                          ? const Color(0xFFA7F3D0)
                          : _isSuccess == false
                              ? const Color(0xFFFECACA)
                              : const Color(0xFFBFDBFE),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _isSuccess == true
                            ? Icons.check_circle_rounded
                            : _isSuccess == false
                                ? Icons.error_rounded
                                : Icons.sync_rounded,
                        size: 16,
                        color: _isSuccess == true
                            ? const Color(0xFF059669)
                            : _isSuccess == false
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF2563EB),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _statusMessage!,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: _isSuccess == true
                                ? const Color(0xFF065F46)
                                : _isSuccess == false
                                    ? const Color(0xFF991B1B)
                                    : const Color(0xFF1E40AF),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 22),

              // Footer Actions
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (widget.initialKey.isNotEmpty)
                    TextButton.icon(
                      icon: const Icon(Icons.delete_outline, size: 16, color: Color(0xFFDC2626)),
                      label: const Text('Remove Key', style: TextStyle(color: Color(0xFFDC2626))),
                      onPressed: _clearKey,
                    )
                  else
                    const SizedBox.shrink(),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        icon: _isTesting || _isSaving
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.verified_outlined, size: 18),
                        label: Text(_isTesting ? 'Verifying...' : _isSaving ? 'Saving...' : 'Verify & Save Key'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: (_isTesting || _isSaving) ? null : _testAndSave,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepRow(int number, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFF2563EB).withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF2563EB)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 11.8, color: Color(0xFF475569), height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}
