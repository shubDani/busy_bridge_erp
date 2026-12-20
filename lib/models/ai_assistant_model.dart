import 'package:flutter/material.dart';
import 'item_model.dart';

enum AiQueryIntent {
  stockSearch,
  lowStock,
  dispatches,
  deadStock,
  valuation,
  reorder,
  general,
}

enum AiActionType {
  openDatabase,
  openReorder,
  openCleaner,
  openScanner,
  openInvoiceIntake,
  openLogs,
}

class AiAssistantAction {
  final String label;
  final IconData icon;
  final AiActionType type;
  final dynamic payload;

  const AiAssistantAction({
    required this.label,
    required this.icon,
    required this.type,
    this.payload,
  });
}

class AiAssistantResponse {
  final String query;
  final String headline;
  final String answerMarkdown;
  final AiQueryIntent intent;
  final List<ItemModel> relevantItems;
  final Map<String, dynamic> kpis;
  final List<AiAssistantAction> actions;
  final DateTime timestamp;

  AiAssistantResponse({
    required this.query,
    required this.headline,
    required this.answerMarkdown,
    required this.intent,
    this.relevantItems = const [],
    this.kpis = const {},
    this.actions = const [],
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

