import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/database/app_database.dart';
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

class _TxDetailDialog extends ConsumerStatefulWidget {
  const _TxDetailDialog({required this.txId});

  final String txId;

  @override
  ConsumerState<_TxDetailDialog> createState() => _TxDetailDialogState();
}

class _TxDetailDialogState extends ConsumerState<_TxDetailDialog> {
  bool _editing = false;
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String _categoryId = 'c_other';
  DateTime _occurredAt = DateTime.now();

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _enterEditMode(TransactionRow tx) {
    _amountCtrl.text = tx.amountCents % 100 == 0
        ? '${tx.amountCents ~/ 100}'
        : (tx.amountCents / 100).toStringAsFixed(2);
    _noteCtrl.text = tx.note;
    _categoryId = tx.categoryId;
    _occurredAt = DateTime.fromMillisecondsSinceEpoch(tx.occurredAt);
    setState(() => _editing = true);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _occurredAt,
      firstDate: DateTime(2018, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _occurredAt = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _occurredAt.hour,
        _occurredAt.minute,
      );
    });
  }

  Future<void> _saveEdit(TransactionRow tx) async {
    final parsed = double.tryParse(_amountCtrl.text.trim());
    if (parsed == null || parsed <= 0) return;
    final cents = (parsed * 100).round();
    final db = ref.read(databaseProvider);
    await db.updateTransaction(
      txId: tx.id,
      amountCents: cents,
      categoryId: _categoryId,
      note: _noteCtrl.text.trim(),
      occurredAt: _occurredAt,
    );
    ref.read(activeMonthProvider.notifier).setMonth(monthKeyOf(_occurredAt));
    if (mounted) {
      setState(() => _editing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final txs = ref.watch(transactionsStreamProvider).value ?? [];
    final cats = ref.watch(categoriesStreamProvider).value ?? [];
    final tx = txs.where((t) => t.id == widget.txId).firstOrNull;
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

    if (_editing) {
      final typeCats = cats.where((e) => e.type == tx.type).toList();
      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        backgroundColor: c.surface,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '编辑账单',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                  IconButton(
                    onPressed: () => setState(() => _editing = false),
                    icon: Icon(Icons.close_rounded,
                        size: 18, color: c.textSecondary),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: c.canvas,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('¥',
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w500,
                            color: c.textSecondary)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TextField(
                        controller: _amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _noteCtrl,
                style: TextStyle(fontSize: 13.5, color: c.textPrimary),
                decoration: InputDecoration(
                  hintText: '备注',
                  hintStyle: TextStyle(fontSize: 12.5, color: c.textTertiary),
                  filled: true,
                  fillColor: c.canvas,
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _pickDate,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: c.canvas,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('日期',
                          style:
                              TextStyle(fontSize: 12.5, color: c.textSecondary)),
                      Row(
                        children: [
                          Text(
                            '${_occurredAt.year}年${_occurredAt.month}月${_occurredAt.day}日',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: c.textPrimary,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.chevron_right_rounded,
                              size: 16, color: c.textTertiary),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: typeCats.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, idx) {
                    final item = typeCats[idx];
                    final selected = item.id == _categoryId;
                    return InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => setState(() => _categoryId = item.id),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                        decoration: BoxDecoration(
                          color: selected ? c.brandSoft : c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              categoryIconData(item.iconKey),
                              size: 13,
                              color: selected ? c.brand : c.textSecondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              item.name,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: selected ? c.brand : c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() => _editing = false),
                    style: TextButton.styleFrom(
                      backgroundColor: c.surfaceSubtle,
                      foregroundColor: c.textSecondary,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('取消', style: TextStyle(fontSize: 13)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => _saveEdit(tx),
                      style: FilledButton.styleFrom(
                        backgroundColor: c.brandStrong,
                        foregroundColor: c.brandFg,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        '保存',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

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
                TextButton(
                  onPressed: () => _enterEditMode(tx),
                  style: TextButton.styleFrom(
                    foregroundColor: c.brand,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                  ),
                  child: const Text('编辑',
                      style:
                          TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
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
