import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/busy_sql_sync_service.dart';
import '../../services/app_theme_service.dart';

class BusySyncActivityPanel extends StatefulWidget {
  const BusySyncActivityPanel({
    super.key,
    required this.onClose,
    this.expanded = false,
  });

  final VoidCallback onClose;
  final bool expanded;

  @override
  State<BusySyncActivityPanel> createState() => _BusySyncActivityPanelState();
}

class _BusySyncActivityPanelState extends State<BusySyncActivityPanel> {
  Timer? _expiryTimer;

  @override
  void initState() {
    super.initState();
    unawaited(BusySqlSyncService().pruneActivity());
    _expiryTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(BusySqlSyncService().pruneActivity()),
    );
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 16,
      color: AppThemeService().cardBackgroundColor,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: (MediaQuery.sizeOf(context).width - 32)
            .clamp(280.0, 520.0)
            .toDouble(),
        height: (MediaQuery.sizeOf(context).height - 120)
            .clamp(260.0, 480.0)
            .toDouble(),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
              color: const Color(0xFF0F172A),
              child: Row(
                children: [
                  const Icon(
                    Icons.sync_alt_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'BUSY activity',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Fetched or changed in the last 2 hours',
                          style: TextStyle(
                            color: Color(0xFFCBD5E1),
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Close activity',
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close, color: Colors.white, size: 18),
                  ),
                ],
              ),
            ),
            ValueListenableBuilder<BusySyncResult?>(
              valueListenable: BusySqlSyncService().lastSyncResultNotifier,
              builder: (context, result, _) {
                if (result == null) return const SizedBox.shrink();
                final color = result.success
                    ? const Color(0xFF059669)
                    : const Color(0xFFDC2626);
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: result.success
                        ? const Color(0xFFECFDF5)
                        : const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: result.success
                          ? const Color(0xFFA7F3D0)
                          : const Color(0xFFFECACA),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        result.success
                            ? Icons.check_circle_outline
                            : Icons.error_outline,
                        color: color,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          result.message,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: color,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            Expanded(
              child: ValueListenableBuilder<List<BusySyncActivity>>(
                valueListenable: BusySqlSyncService().activityNotifier,
                builder: (context, activities, _) {
                  if (activities.isEmpty) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'No BUSY records have been fetched or changed in the last 2 hours.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(10),
                    itemCount: activities.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, index) =>
                        _ActivityCard(activity: activities[index]),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.activity});

  final BusySyncActivity activity;

  @override
  Widget build(BuildContext context) {
    final time = DateFormat('dd MMM, hh:mm a').format(activity.timestamp);
    final fields = activity.details.entries
        .where(
          (entry) =>
              entry.value != null && entry.value.toString().trim().isNotEmpty,
        )
        .toList();
    return Card(
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        leading: CircleAvatar(
          radius: 15,
          backgroundColor: const Color(0xFFEFF6FF),
          child: Icon(
            _iconFor(activity.type),
            size: 15,
            color: const Color(0xFF2563EB),
          ),
        ),
        title: Text(
          activity.summary,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '$time  •  ${activity.type}',
          style: const TextStyle(fontSize: 9.5, color: Color(0xFF64748B)),
        ),
        children: [
          for (final entry in fields)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 100,
                    child: Text(
                      _label(entry.key),
                      style: const TextStyle(
                        fontSize: 9.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      entry.value.toString(),
                      style: const TextStyle(
                        fontSize: 9.5,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  IconData _iconFor(String type) {
    final normalized = type.toLowerCase();
    if (normalized.contains('purchase')) return Icons.local_shipping_outlined;
    if (normalized.contains('invoice') || normalized.contains('sale')) {
      return Icons.receipt_long_outlined;
    }
    if (normalized.contains('challan')) {
      return Icons.outbox_outlined;
    }
    return Icons.inventory_2_outlined;
  }

  String _label(String key) {
    final spaced = key.replaceAllMapped(
      RegExp(r'([A-Z])'),
      (match) => ' ${match.group(1)}',
    );
    return '${spaced[0].toUpperCase()}${spaced.substring(1)}:';
  }
}
