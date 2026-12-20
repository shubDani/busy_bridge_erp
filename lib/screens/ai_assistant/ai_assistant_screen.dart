import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../services/ai_assistant_service.dart';
import '../../services/gemini_config.dart';
import '../../services/supabase_service.dart';
import '../../services/app_theme_service.dart';
import '../../utils/responsive_layout.dart';

class AiAssistantScreen extends StatefulWidget {
  final void Function(int tabIndex)? onNavigate;

  const AiAssistantScreen({super.key, this.onNavigate});

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final TextEditingController _queryController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  bool _isProcessing = false;
  String _geminiApiKey = '';
  final List<AiAssistantResponse> _history = [];

  @override
  void initState() {
    super.initState();
    _loadApiKey();
  }

  @override
  void dispose() {
    _queryController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadApiKey() async {
    final key = await GeminiConfig.getApiKey();
    if (mounted) setState(() => _geminiApiKey = key);
  }

  void _showApiKeyDialog() {
    GeminiConfig.showConfigDialog(context, onSaved: _loadApiKey);
  }

  Future<void> _runQuery(String queryText) async {
    if (queryText.trim().isEmpty) return;

    setState(() => _isProcessing = true);
    _queryController.text = queryText;

    final supabaseService = SupabaseService();
    final items = supabaseService.inventory;
    final logs = supabaseService.stockLogs;

    try {
      final response = await AiAssistantService.processQuery(
        query: queryText,
        items: items,
        logs: logs,
        geminiApiKey: _geminiApiKey.isNotEmpty ? _geminiApiKey : null,
      );

      if (mounted) {
        setState(() {
          _history.insert(0, response);
          _isProcessing = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isProcessing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _executeAction(AiAssistantAction action) {
    if (widget.onNavigate == null) return;
    switch (action.type) {
      case AiActionType.openDatabase:
        widget.onNavigate!(1); // Database tab
        break;
      case AiActionType.openScanner:
        widget.onNavigate!(3); // Scanner tab
        break;
      case AiActionType.openReorder:
        widget.onNavigate!(4); // Procurement Reorder tab
        break;
      case AiActionType.openCleaner:
        widget.onNavigate!(5); // Catalog Cleaner tab
        break;
      default:
        widget.onNavigate!(1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = ResponsiveLayout.isMobile(context);

    return Scaffold(
      backgroundColor: AppThemeService().pageBackgroundColor,
      appBar: AppBar(
        backgroundColor: AppThemeService().headerBackgroundColor,
        elevation: 1,
        leading: widget.onNavigate != null
            ? IconButton(
                icon: Icon(Icons.arrow_back_rounded, color: AppThemeService().primaryTextColor),
                tooltip: 'Back to Dashboard (Esc)',
                onPressed: () => widget.onNavigate!(0),
              )
            : null,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF2563EB), Color(0xFF7C3AED)],
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.psychology_rounded, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ask My Warehouse',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppThemeService().primaryTextColor,
                  ),
                ),
                Text(
                  'Natural Language & Voice ERP Assistant',
                  style: TextStyle(fontSize: 11, color: AppThemeService().secondaryTextColor),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Gemini AI API Key',
            icon: Icon(
              Icons.key_rounded,
              color: _geminiApiKey.isNotEmpty ? const Color(0xFF10B981) : const Color(0xFF64748B),
              size: 20,
            ),
            onPressed: _showApiKeyDialog,
          ),
          IconButton(
            tooltip: 'Clear Chat History',
            icon: const Icon(Icons.delete_sweep_outlined, color: Color(0xFF64748B), size: 20),
            onPressed: () {
              setState(() => _history.clear());
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          // 1. TOP PRESET PROMPT CHIPS
          Container(
            color: AppThemeService().headerBackgroundColor,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: AiAssistantService.presetPrompts.map((prompt) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: ActionChip(
                      backgroundColor: AppThemeService().inputFillColor,
                      side: BorderSide(color: AppThemeService().borderColor),
                      avatar: const Icon(Icons.auto_awesome, size: 14, color: Color(0xFF2563EB)),
                      label: Text(
                        prompt,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppThemeService().primaryTextColor),
                      ),
                      onPressed: () => _runQuery(prompt),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          Divider(height: 1, color: AppThemeService().borderColor),

          // 2. QUERY RESULTS / CHAT HISTORY
          Expanded(
            child: _isProcessing && _history.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const CircularProgressIndicator(strokeWidth: 3),
                        const SizedBox(height: 14),
                        Text('Analyzing warehouse catalog & audit logs...', style: TextStyle(color: AppThemeService().secondaryTextColor)),
                      ],
                    ),
                  )
                : _history.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.chat_bubble_outline_rounded, size: 56, color: Colors.blueGrey[200]),
                            const SizedBox(height: 12),
                            Text(
                              'Ask anything about your warehouse stock, dispatches, or catalog',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppThemeService().primaryTextColor),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Tap any preset prompt above or type in English / Hinglish',
                              style: TextStyle(fontSize: 12, color: AppThemeService().secondaryTextColor),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        padding: EdgeInsets.symmetric(
                          horizontal: isMobile ? 12 : 24,
                          vertical: 16,
                        ),
                        itemCount: _history.length,
                        itemBuilder: (context, index) {
                          return _buildResponseCard(_history[index], isMobile);
                        },
                      ),
          ),

          // 3. INPUT BAR
          Container(
            padding: EdgeInsets.all(isMobile ? 10 : 16),
            decoration: BoxDecoration(
              color: AppThemeService().headerBackgroundColor,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: AppThemeService().isDark ? 0.3 : 0.05),
                  offset: const Offset(0, -2),
                  blurRadius: 10,
                ),
              ],
            ),
            child: SafeArea(
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _queryController,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _runQuery,
                      style: TextStyle(color: AppThemeService().primaryTextColor),
                      decoration: InputDecoration(
                        hintText: 'Ask warehouse (e.g. "Pin bar stock < 50", "Aaj kya dispatch hua?")...',
                        hintStyle: TextStyle(fontSize: isMobile ? 12.5 : 13.5, color: AppThemeService().secondaryTextColor),
                        prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF2563EB)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        filled: true,
                        fillColor: AppThemeService().inputFillColor,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide(color: AppThemeService().borderColor),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: const BorderSide(color: Color(0xFF2563EB), width: 1.5),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: const Color(0xFF2563EB),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _isProcessing ? null : () => _runQuery(_queryController.text),
                      child: Padding(
                        padding: EdgeInsets.all(isMobile ? 10 : 12),
                        child: _isProcessing
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.send_rounded, color: Colors.white, size: 20),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResponseCard(AiAssistantResponse response, bool isMobile) {
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: AppThemeService().cardBackgroundColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppThemeService().borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: AppThemeService().isDark ? 0.3 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header query pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: AppThemeService().inputFillColor,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.person_outline_rounded, size: 16, color: Color(0xFF64748B)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '"${response.query}"',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppThemeService().primaryTextColor,
                    ),
                  ),
                ),
                Text(
                  DateFormat('hh:mm a').format(response.timestamp),
                  style: TextStyle(fontSize: 11, color: AppThemeService().secondaryTextColor),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: AppThemeService().borderColor),

          Padding(
            padding: EdgeInsets.all(isMobile ? 14 : 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Headline
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(Icons.auto_awesome, color: Color(0xFF2563EB), size: 16),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        response.headline,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          color: AppThemeService().primaryTextColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Narrative answer
                Text(
                  response.answerMarkdown,
                  style: TextStyle(
                    fontSize: 13,
                    color: AppThemeService().primaryTextColor,
                    height: 1.45,
                  ),
                ),

                // KPI Metrics row
                if (response.kpis.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: response.kpis.entries.map((entry) {
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppThemeService().inputFillColor,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppThemeService().borderColor),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${entry.key}: ',
                              style: TextStyle(fontSize: 11.5, color: AppThemeService().secondaryTextColor, fontWeight: FontWeight.w500),
                            ),
                            Text(
                              entry.value.toString(),
                              style: TextStyle(fontSize: 11.5, color: AppThemeService().primaryTextColor, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ],

                // Action Buttons
                if (response.actions.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: response.actions.map((act) {
                      return OutlinedButton.icon(
                        icon: Icon(act.icon, size: 15, color: const Color(0xFF2563EB)),
                        label: Text(
                          act.label,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF2563EB)),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFFBFDBFE)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          backgroundColor: const Color(0xFFEFF6FF),
                        ),
                        onPressed: () => _executeAction(act),
                      );
                    }).toList(),
                  ),
                ],

                // Matched Items Preview
                if (response.relevantItems.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Matched Items Overview',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      children: response.relevantItems.take(5).map((it) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: const BoxDecoration(
                            border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      it.name,
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      it.group,
                                      style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: it.stock <= 5
                                      ? const Color(0xFFFEE2E2)
                                      : const Color(0xFFDCFCE7),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${it.stock.toInt()} ${it.unit}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: it.stock <= 5 ? const Color(0xFFDC2626) : const Color(0xFF16A34A),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  if (response.relevantItems.length > 5) ...[
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        '+ ${response.relevantItems.length - 5} more items in results',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontStyle: FontStyle.italic),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
