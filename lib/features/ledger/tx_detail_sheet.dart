import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/worthly_colors.dart';
import '../../core/utils/category_icons.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_format.dart';
import '../../providers/app_providers.dart';

Future<void> showTransactionDetailDialog(BuildContext context, String txId) {
  return showDialog<void>(
    context: context,
    builder: (_) => _TxDetailDialog(txId: txId),
  );
}

class _TxDetailDialog extends ConsumerWidget {
  const _TxDetailDialog({required this.txId});

  final String txId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final txs = ref.watch(transactionsStreamProvider).value ?? [];
    final cats = ref.watch(categoriesStreamProvider).value ?? [];
    final tx = txs.where((t) => t.id == txId).firstOrNull;
    if (tx == null) {
      return const SizedBox.shrink();
    }
    final cat = cats.where((e) => e.id == tx.categoryId).firstOrNull;
    final isExpense = tx.type == 'expense';
    final isRefunded = tx.valueStatus == 'refunded';
    final isAvoid = tx.valueStatus == 'avoidable';
    final isWorth = tx.valueStatus == 'worthwhile';
    final dt = DateTime.fromMillisecondsSinceEpoch(tx.occurredAt);
    final db = ref.read(databaseProvider);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      backgroundColor: c.surface,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: c.canvas,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    categoryIconData(cat?.iconKey ?? 'dot'),
                    size: 16,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tx.note.isNotEmpty ? tx.note : (cat?.name ?? '消费'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${cat?.name ?? ''} · ${formatDayHeader(dt)}${tx.recurringRuleId != null ? ' · 定期' : ''}',
                        style: TextStyle(fontSize: 11, color: c.textTertiary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded,
                      size: 18, color: c.textSecondary),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 16),
            MoneyText(
              cents: tx.amountCents,
              fontSize: 30,
              color: isRefunded
                  ? c.textTertiary
                  : (isExpense ? c.textPrimary : c.worthwhile),
              sign: isExpense ? '' : '+',
              lineThrough: isRefunded,
            ),
            if (isExpense && !isRefunded) ...[
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () => db.setTransactionValueStatus(
                        tx.id,
                        isAvoid ? 'normal' : 'avoidable',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            isAvoid ? c.avoidable : c.surfaceSubtle,
                        foregroundColor: isAvoid ? Colors.white : c.textPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        isAvoid ? '已标不值' : '标为不值',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => db.setTransactionValueStatus(
                        tx.id,
                        isWorth ? 'normal' : 'worthwhile',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            isWorth ? c.worthwhile : c.surfaceSubtle,
                        foregroundColor: isWorth ? Colors.white : c.textPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        isWorth ? '已标值得' : '标为值得',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (isAvoid) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: kRegretReasons.map((r) {
                    final selected = tx.regretReason == r.key;
                    return InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => db.setTransactionRegretReason(
                        tx.id,
                        selected ? null : r.key,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: selected ? c.avoidableSoft : c.canvas,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          r.label,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w400,
                            color: selected ? c.avoidable : c.textSecondary,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
            const SizedBox(height: 16),
            Divider(color: c.border, height: 1),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (isExpense)
                  TextButton(
                    onPressed: () async {
                      await db.setTransactionValueStatus(
                        tx.id,
                        isRefunded ? 'normal' : 'refunded',
                      );
                      if (context.mounted) Navigator.of(context).pop();
                    },
                    style: TextButton.styleFrom(
                      backgroundColor: c.surfaceSubtle,
                      foregroundColor: c.textSecondary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      isRefunded ? '撤销退款' : '已退款冲销',
                      style: const TextStyle(fontSize: 12),
                    ),
                  )
                else
                  const SizedBox.shrink(),
                TextButton(
                  onPressed: () async {
                    await db.softDeleteTransaction(tx.id);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: c.avoidable,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    minimumSize: Size.zero,
                  ),
                  child: const Text('删除', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
