import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../services/supabase_service.dart';
import '../../utils/utils.dart';

enum _HistoryMovementFilter { all, stockIn, stockOut }

class HistoryEntryGroup {
  final StockLogModel invoice;
  final List<StockLogModel> challans;

  const HistoryEntryGroup({required this.invoice, this.challans = const []});

  double get issuedQuantity => challans.isEmpty
      ? invoice.change
      : challans.fold<double>(0, (total, challan) => total + challan.change);
}

List<HistoryEntryGroup> groupChallanInvoices(List<StockLogModel> logs) {
  final challansByNumber = <String, List<StockLogModel>>{};
  for (final log in logs) {
    if (log.voucherType.toLowerCase() != 'challan' ||
        log.voucherNo.trim().isEmpty) {
      continue;
    }
    challansByNumber
        .putIfAbsent(log.voucherNo.trim().toLowerCase(), () => [])
        .add(log);
  }

  final groupedChallanIds = <String>{};
  final entries = <HistoryEntryGroup>[];
  for (final log in logs) {
    if (log.voucherType.toLowerCase() != 'invoice') {
      entries.add(HistoryEntryGroup(invoice: log));
      continue;
    }
    final reference = log.refChallanNos.isNotEmpty
        ? log.refChallanNos
        : RegExp(
                r'Billed from Challan\s+(.+?)(?:\)|$)',
                caseSensitive: false,
              ).firstMatch(log.action)?.group(1) ??
              '';
    final challanNumbers = reference
        .split(RegExp(r'[,/|\s]+'))
        .map((number) => number.replaceAll(RegExp(r'[^0-9a-zA-Z\-_]'), ''))
        .where((number) => number.isNotEmpty)
        .map((number) => number.toLowerCase())
        .toSet();
    final linked = <StockLogModel>[];
    for (final number in challanNumbers) {
      for (final challan in challansByNumber[number] ?? const []) {
        final sameParty =
            log.partyName.trim().isEmpty ||
            challan.partyName.trim().toLowerCase() ==
                log.partyName.trim().toLowerCase();
        if (sameParty && groupedChallanIds.add(challan.id)) {
          linked.add(challan);
        }
      }
    }
    linked.sort((first, second) => first.timestamp.compareTo(second.timestamp));
    entries.add(HistoryEntryGroup(invoice: log, challans: linked));
  }

  return entries..removeWhere(
    (entry) =>
        entry.invoice.voucherType.toLowerCase() == 'challan' &&
        groupedChallanIds.contains(entry.invoice.id),
  );
}

class HistoryDialog extends StatelessWidget {
  final String itemId;
  final String itemName;
  final ItemModel? item;

  const HistoryDialog({
    super.key,
    required this.itemId,
    required this.itemName,
    this.item,
  });

  @override
  Widget build(BuildContext context) {
    final SupabaseService dbService = SupabaseService();
    final activeItem =
        item ?? dbService.inventory.where((i) => i.id == itemId).firstOrNull;
    var movementFilter = _HistoryMovementFilter.all;
    final expandedInvoiceIds = <String>{};

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      actionsPadding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'INVENTORY AUDIT TRAIL & PARTY LEDGER',
                style: TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.1,
                ),
              ),
              IconButton(
                icon: const Icon(
                  Icons.close,
                  size: 20,
                  color: Color(0xFF94A3B8),
                ),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            itemName,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 17,
              color: Color(0xFF0F172A),
            ),
          ),

          // Supplier Memory Banner (For PO Making & Sourcing)
          if (activeItem != null && activeItem.lastSupplier.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBFDBFE)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.storefront_rounded,
                    size: 16,
                    color: Color(0xFF2563EB),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF1E3A8A),
                        ),
                        children: [
                          const TextSpan(
                            text: 'Last Supplier: ',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          TextSpan(
                            text: activeItem.lastSupplier,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1D4ED8),
                            ),
                          ),
                          if (activeItem.lastPurchaseRate > 0)
                            TextSpan(
                              text:
                                  '  •  Rate: ₹${activeItem.lastPurchaseRate.toStringAsFixed(2)}',
                            ),
                          if (activeItem.lastPurchaseDate.isNotEmpty)
                            TextSpan(
                              text: ' (${activeItem.lastPurchaseDate})',
                              style: const TextStyle(color: Color(0xFF64748B)),
                            ),
                          if (activeItem.lastPurchaseInvoice.isNotEmpty)
                            TextSpan(
                              text:
                                  ' [Bill #${activeItem.lastPurchaseInvoice}]',
                              style: const TextStyle(
                                color: Color(0xFF475569),
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // BUSY Pricing Intelligence Strip (MRP, Sale Price, Landed Cost)
          if (activeItem != null &&
              (activeItem.salePrice > 0 ||
                  activeItem.effectivePurchasePrice > 0 ||
                  activeItem.mrp.isNotEmpty)) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (activeItem.salePrice > 0)
                  _buildTag(
                    'Sale Price: ₹${activeItem.salePrice % 1 == 0 ? activeItem.salePrice.toInt() : activeItem.salePrice.toStringAsFixed(2)}',
                    const Color(0xFF059669),
                    const Color(0xFFECFDF5),
                  ),
                if (activeItem.effectivePurchasePrice > 0)
                  _buildTag(
                    activeItem.purchasePrice > 0
                        ? 'Master Purchase: ₹${activeItem.purchasePrice % 1 == 0 ? activeItem.purchasePrice.toInt() : activeItem.purchasePrice.toStringAsFixed(2)}'
                        : 'Last Purchase Rate: ₹${activeItem.lastPurchaseRate % 1 == 0 ? activeItem.lastPurchaseRate.toInt() : activeItem.lastPurchaseRate.toStringAsFixed(2)}',
                    const Color(0xFF2563EB),
                    const Color(0xFFEFF6FF),
                  ),
                if (activeItem.mrp.isNotEmpty)
                  _buildTag(
                    'MRP: ₹${activeItem.mrp}',
                    const Color(0xFFD97706),
                    const Color(0xFFFFFBEB),
                  ),
              ],
            ),
          ],
        ],
      ),
      content: SizedBox(
        width: ResponsiveLayout.dialogWidth(context, maxWidth: 650),
        height: ResponsiveLayout.dialogHeight(context, maxHeight: 480),
        child: StatefulBuilder(
          builder: (context, setState) {
            void selectFilter(_HistoryMovementFilter filter) {
              setState(() => movementFilter = filter);
            }

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      _movementFilterChip(
                        'All',
                        _HistoryMovementFilter.all,
                        Icons.receipt_long_outlined,
                        movementFilter,
                        selectFilter,
                      ),
                      _movementFilterChip(
                        'Stock In',
                        _HistoryMovementFilter.stockIn,
                        Icons.south_west_rounded,
                        movementFilter,
                        selectFilter,
                      ),
                      _movementFilterChip(
                        'Stock Out',
                        _HistoryMovementFilter.stockOut,
                        Icons.north_east_rounded,
                        movementFilter,
                        selectFilter,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: StreamBuilder<List<StockLogModel>>(
                    stream: dbService.getItemLogs(itemId, itemName: itemName),
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final logs = snapshot.data!;
                      final visibleEntries = groupChallanInvoices(logs).where((
                        entry,
                      ) {
                        final log = entry.invoice;
                        switch (movementFilter) {
                          case _HistoryMovementFilter.all:
                            return true;
                          case _HistoryMovementFilter.stockIn:
                            return entry.challans.isEmpty && log.change > 0;
                          case _HistoryMovementFilter.stockOut:
                            // Converted invoices carry the sale rate without
                            // deducting stock a second time.
                            return entry.issuedQuantity < 0 ||
                                log.voucherType.toLowerCase() == 'invoice';
                        }
                      }).toList();

                      if (visibleEntries.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.history_rounded,
                                  size: 48,
                                  color: Color(0xFFCBD5E1),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  snapshot.hasError
                                      ? 'Could not load cloud history for this item.'
                                      : logs.isEmpty
                                      ? 'No transaction history found for this item.'
                                      : 'No matching stock movements.',
                                  style: const TextStyle(
                                    color: Color(0xFF64748B),
                                    fontSize: 14,
                                  ),
                                ),
                                if (snapshot.hasError) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    snapshot.error.toString(),
                                    textAlign: TextAlign.center,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFFB91C1C),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      }

                      return ListView.separated(
                        itemCount: visibleEntries.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final entry = visibleEntries[index];
                          final log = entry.invoice;
                          final hasLinkedChallans = entry.challans.isNotEmpty;
                          final isExpanded = expandedInvoiceIds.contains(
                            log.id,
                          );
                          final displayChange = hasLinkedChallans
                              ? entry.issuedQuantity
                              : log.change;

                          // Date formatting: DD-MM-YYYY
                          final dateStr =
                              "${log.timestamp.day.toString().padLeft(2, '0')}-${log.timestamp.month.toString().padLeft(2, '0')}-${log.timestamp.year}";

                          // Time formatting: 10:40 AM
                          int hour = log.timestamp.hour;
                          String ampm = hour >= 12 ? 'PM' : 'AM';
                          if (hour > 12) hour -= 12;
                          if (hour == 0) hour = 12;
                          final timeStr =
                              "${hour.toString().padLeft(2, '0')}:${log.timestamp.minute.toString().padLeft(2, '0')} $ampm";

                          final isPositive = displayChange > 0;
                          final isZero = displayChange == 0;
                          final vchLower = log.voucherType.toLowerCase();
                          final actionLower = log.action.toLowerCase();

                          final isChallan =
                              vchLower == 'challan' ||
                              actionLower.contains('challan');
                          final isInvoice =
                              vchLower == 'invoice' ||
                              actionLower.contains('invoice');
                          final isPurchase =
                              vchLower == 'purchase' ||
                              actionLower.contains('purchase');
                          final isSalesReturn =
                              vchLower == 'sales return' ||
                              actionLower.contains('sales return');
                          final isPurchaseReturn =
                              vchLower == 'purchase return' ||
                              actionLower.contains('purchase return');
                          final rateLabel = isPurchase
                              ? 'Supplier invoice rate'
                              : isPurchaseReturn
                              ? 'Purchase return rate'
                              : isChallan || isInvoice || isSalesReturn
                              ? 'Sale rate'
                              : 'Rate';
                          final documentLabel = isInvoice
                              ? 'Invoice #${log.voucherNo}'
                              : isPurchase
                              ? 'Purchase #${log.voucherNo}'
                              : isSalesReturn
                              ? 'Sales Return #${log.voucherNo}'
                              : isPurchaseReturn
                              ? 'Purchase Return #${log.voucherNo}'
                              : '${log.voucherType} #${log.voucherNo}';
                          final documentColor = isPurchase || isSalesReturn
                              ? const Color(0xFF059669)
                              : isPurchaseReturn
                              ? const Color(0xFFE11D48)
                              : const Color(0xFF2563EB);
                          final documentBackground = isPurchase || isSalesReturn
                              ? const Color(0xFFECFDF5)
                              : isPurchaseReturn
                              ? const Color(0xFFFFF1F2)
                              : const Color(0xFFEFF6FF);
                          final isCompact = ResponsiveLayout.isMobile(context);
                          final quantityBalance = Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                isZero
                                    ? '0 ${log.unit}'
                                    : '${isPositive ? '+' : ''}${UnitHelper.formatQty(displayChange)} ${log.unit}',
                                style: TextStyle(
                                  color: isZero
                                      ? const Color(0xFF64748B)
                                      : isPositive
                                      ? const Color(0xFF059669)
                                      : const Color(0xFFDC2626),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Bal: ${UnitHelper.formatQty(log.balance)} ${log.unit}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF64748B),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          );

                          return Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isZero
                                        ? const Color(0xFFE2E8F0)
                                        : isPositive
                                        ? const Color(0xFFA7F3D0)
                                        : const Color(0xFFFECACA),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Status Icon
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: isZero
                                            ? const Color(0xFFF1F5F9)
                                            : isPositive
                                            ? const Color(0xFFECFDF5)
                                            : const Color(0xFFFEF2F2),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        isZero
                                            ? Icons.receipt_long_rounded
                                            : isSalesReturn
                                            ? Icons.assignment_return_rounded
                                            : isPurchaseReturn
                                            ? Icons.keyboard_return_rounded
                                            : isPositive
                                            ? Icons.add_circle_outline_rounded
                                            : Icons
                                                  .remove_circle_outline_rounded,
                                        size: 18,
                                        color: isZero
                                            ? const Color(0xFF64748B)
                                            : isSalesReturn
                                            ? const Color(0xFF7C3AED)
                                            : isPurchaseReturn
                                            ? const Color(0xFFE11D48)
                                            : isPositive
                                            ? const Color(0xFF059669)
                                            : const Color(0xFFDC2626),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          if (log.partyName.isNotEmpty) ...[
                                            Row(
                                              children: [
                                                Icon(
                                                  (isPurchase ||
                                                          isPurchaseReturn)
                                                      ? Icons.business_rounded
                                                      : Icons
                                                            .person_outline_rounded,
                                                  size: 14,
                                                  color: isPurchase
                                                      ? const Color(0xFF059669)
                                                      : isSalesReturn
                                                      ? const Color(0xFF7C3AED)
                                                      : const Color(0xFF2563EB),
                                                ),
                                                const SizedBox(width: 4),
                                                Expanded(
                                                  child: Text(
                                                    'Party: ${log.partyName}',
                                                    style: const TextStyle(
                                                      fontSize: 13.5,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Color(0xFF1E3A8A),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                          ],
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              _buildTag(
                                                documentLabel,
                                                documentColor,
                                                documentBackground,
                                              ),
                                              if (hasLinkedChallans)
                                                _buildTag(
                                                  'Challan${entry.challans.length == 1 ? '' : 's'} ${entry.challans.map((challan) => '#${challan.voucherNo}').join(', ')}',
                                                  const Color(0xFFD97706),
                                                  const Color(0xFFFFFBEB),
                                                )
                                              else if (log
                                                  .refChallanNos
                                                  .isNotEmpty)
                                                _buildTag(
                                                  'From Challan ${log.refChallanNos}',
                                                  const Color(0xFFD97706),
                                                  const Color(0xFFFFFBEB),
                                                ),
                                              if (log
                                                      .refChallanNos
                                                      .isNotEmpty &&
                                                  !hasLinkedChallans)
                                                _buildTag(
                                                  'From Challan ${log.refChallanNos}',
                                                  const Color(0xFFD97706),
                                                  const Color(0xFFFFFBEB),
                                                ),
                                              if (log.rate > 0)
                                                _buildTag(
                                                  '$rateLabel: ₹${_formatRate(log.rate)} / ${log.unit}',
                                                  isPurchase || isPurchaseReturn
                                                      ? const Color(0xFF2563EB)
                                                      : const Color(0xFF059669),
                                                  isPurchase || isPurchaseReturn
                                                      ? const Color(0xFFEFF6FF)
                                                      : const Color(0xFFECFDF5),
                                                ),
                                              if (hasLinkedChallans)
                                                ActionChip(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  avatar: Icon(
                                                    isExpanded
                                                        ? Icons.expand_less
                                                        : Icons.expand_more,
                                                    size: 17,
                                                  ),
                                                  label: Text(
                                                    isExpanded
                                                        ? 'Hide challan details'
                                                        : 'Show challan details',
                                                  ),
                                                  onPressed: () {
                                                    setState(() {
                                                      if (isExpanded) {
                                                        expandedInvoiceIds
                                                            .remove(log.id);
                                                      } else {
                                                        expandedInvoiceIds.add(
                                                          log.id,
                                                        );
                                                      }
                                                    });
                                                  },
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          Row(
                                            children: [
                                              const Icon(
                                                Icons.calendar_today_outlined,
                                                size: 12,
                                                color: Color(0xFF94A3B8),
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                '$dateStr  $timeStr',
                                                style: const TextStyle(
                                                  fontSize: 11.5,
                                                  color: Color(0xFF64748B),
                                                ),
                                              ),
                                              if (hasLinkedChallans) ...[
                                                const SizedBox(width: 8),
                                                Text(
                                                  '${entry.challans.length} linked challan${entry.challans.length == 1 ? '' : 's'}',
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    color: Color(0xFF64748B),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (!isCompact) quantityBalance,
                                    IconButton(
                                      tooltip: 'Delete invoice history entry',
                                      onPressed: () => _confirmAndDeleteLog(
                                        context,
                                        dbService,
                                        log,
                                      ),
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: Color(0xFFDC2626),
                                        size: 20,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (hasLinkedChallans && isExpanded) ...[
                                const SizedBox(height: 6),
                                for (final challan in entry.challans)
                                  _buildLinkedChallan(challan),
                              ],
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0F172A),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          ),
          onPressed: () => Navigator.pop(context),
          child: const Text('Close Audit Trail'),
        ),
      ],
    );
  }

  Future<void> _confirmAndDeleteLog(
    BuildContext context,
    SupabaseService dbService,
    StockLogModel log,
  ) async {
    final stockChange = log.affectsStock ? -log.change : 0.0;
    final changeText = stockChange == 0
        ? 'This entry does not affect stock.'
        : 'Current stock will change by '
              '${stockChange > 0 ? '+' : ''}${UnitHelper.formatQty(stockChange)} ${log.unit}. '
              'Later history balances will be adjusted too.';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete history entry?'),
        content: Text('$changeText This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep entry'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete entry'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await dbService.deleteStockLog(log);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('History entry deleted and stock updated.'),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Widget _buildLinkedChallan(StockLogModel challan) {
    final date =
        '${challan.timestamp.day.toString().padLeft(2, '0')}-'
        '${challan.timestamp.month.toString().padLeft(2, '0')}-'
        '${challan.timestamp.year}';
    final quantity =
        '${challan.change > 0 ? '+' : ''}${UnitHelper.formatQty(challan.change)} '
        '${challan.unit}';

    return Container(
      margin: const EdgeInsets.only(left: 18, bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        border: Border.all(color: const Color(0xFFFDE68A)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.subdirectory_arrow_right_rounded,
            size: 17,
            color: Color(0xFFD97706),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _buildTag(
                  'Challan #${challan.voucherNo}',
                  const Color(0xFFD97706),
                  Colors.white,
                ),
                Text(
                  date,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF475569),
                  ),
                ),
                if (challan.partyName.isNotEmpty)
                  Text(
                    challan.partyName,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF475569),
                    ),
                  ),
                Text(
                  quantity,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFDC2626),
                  ),
                ),
                if (challan.rate > 0)
                  Text(
                    'Rate: ₹${_formatRate(challan.rate)} / ${challan.unit}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF059669),
                    ),
                  ),
                Text(
                  'Bal: ${UnitHelper.formatQty(challan.balance)} ${challan.unit}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTag(String text, Color textColor, Color bgColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: textColor.withValues(alpha: 0.3)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
      ),
    );
  }

  String _formatRate(double rate) =>
      rate % 1 == 0 ? rate.toInt().toString() : rate.toStringAsFixed(2);

  Widget _movementFilterChip(
    String label,
    _HistoryMovementFilter filter,
    IconData icon,
    _HistoryMovementFilter selectedFilter,
    ValueChanged<_HistoryMovementFilter> onSelected,
  ) {
    return ChoiceChip(
      label: Text(label),
      avatar: Icon(icon, size: 16),
      selected: selectedFilter == filter,
      onSelected: (_) => onSelected(filter),
      selectedColor: const Color(0xFFEFF6FF),
      side: BorderSide(
        color: selectedFilter == filter
            ? const Color(0xFF2563EB)
            : const Color(0xFFE2E8F0),
      ),
      labelStyle: TextStyle(
        color: selectedFilter == filter
            ? const Color(0xFF1D4ED8)
            : const Color(0xFF475569),
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
