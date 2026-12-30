import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/domain/insights_engine.dart';
import '../../core/theme/worthly_colors.dart';
import '../../core/utils/category_icons.dart';
import '../../core/utils/money_format.dart';
import '../../providers/app_providers.dart';

Future<void> showRecurringSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _RecurringSheet(),
  );
}

class _RecurringSheet extends ConsumerStatefulWidget {
  const _RecurringSheet();

  @override
  ConsumerState<_RecurringSheet> createState() => _RecurringSheetState();
}

class _RecurringSheetState extends ConsumerState<_RecurringSheet> {
  bool _showAddForm = false;
  final _titleController = TextEditingController();
  final _amountController = TextEditingController();
  final _dayController = TextEditingController(text: '15');
  String _selectedCatId = 'c_comm';
  String _cycle = 'monthly';

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _dayController.dispose();
    super.dispose();
  }

  Future<void> _submitRule() async {
    final title = _titleController.text.trim();
    final amount = double.tryParse(_amountController.text.trim());
    final day = int.tryParse(_dayController.text.trim()) ?? 15;
    if (title.isEmpty || amount == null || amount <= 0) return;

    await ref.read(databaseProvider).createRecurringRule(
          title: title,
          amountCents: (amount * 100).round(),
          categoryId: _selectedCatId,
          cycle: _cycle,
          billingDay: day.clamp(1, 31),
        );
    _titleController.clear();
    _amountController.clear();
    setState(() => _showAddForm = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final rules = ref.watch(recurringRulesStreamProvider).value ?? [];
    final categories = ref.watch(categoriesStreamProvider).value ?? [];
    final expenseCats = categories.where((e) => e.type == 'expense').toList();

    final totals = InsightsEngine.computeRecurringTotals(
      rules
          .map((r) => RecurringRateItem(
                cycle: r.cycle,
                amountCents: r.amountCents,
                status: r.status,
              ))
          .toList(),
    );

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 18,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.82,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '定期与订阅',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                Row(
                  children: [
                    TextButton(
                      onPressed: () =>
                          setState(() => _showAddForm = !_showAddForm),
                      style: TextButton.styleFrom(
                        backgroundColor: c.brandSoft,
                        foregroundColor: c.brand,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        _showAddForm ? '收起' : '+ 新增',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded,
                          size: 18, color: c.textSecondary),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Monthly & Annualized Summary
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: c.canvas,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: c.border),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('每月固定',
                          style: TextStyle(fontSize: 11, color: c.textSecondary)),
                      const SizedBox(height: 4),
                      MoneyText(
                        cents: totals.monthlyEquivalentCents,
                        fontSize: 19,
                        compact: true,
                        color: c.textPrimary,
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('折合每年',
                          style: TextStyle(fontSize: 11, color: c.textSecondary)),
                      const SizedBox(height: 4),
                      MoneyText(
                        cents: totals.annualizedCents,
                        fontSize: 19,
                        compact: true,
                        color: c.brand,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_showAddForm) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.canvas,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: c.borderStrong),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _CompactField(
                            controller: _titleController,
                            hint: '名称，如 音乐会员',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _CompactField(
                            controller: _amountController,
                            hint: '金额 (元)',
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                    decimal: true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: expenseCats.any((e) => e.id == _selectedCatId)
                                ? _selectedCatId
                                : (expenseCats.isNotEmpty
                                    ? expenseCats.first.id
                                    : null),
                            decoration: _dropdownDecoration(c),
                            style: TextStyle(fontSize: 12, color: c.textPrimary),
                            dropdownColor: c.surface,
                            items: expenseCats
                                .map((cat) => DropdownMenuItem(
                                      value: cat.id,
                                      child: Text(cat.name),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _selectedCatId = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _cycle,
                            decoration: _dropdownDecoration(c),
                            style: TextStyle(fontSize: 12, color: c.textPrimary),
                            dropdownColor: c.surface,
                            items: const [
                              DropdownMenuItem(value: 'monthly', child: Text('每月')),
                              DropdownMenuItem(value: 'yearly', child: Text('每年')),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => _cycle = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 68,
                          child: _CompactField(
                            controller: _dayController,
                            hint: '日',
                            keyboardType: TextInputType.number,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => setState(() => _showAddForm = false),
                          child: Text('取消',
                              style: TextStyle(
                                  fontSize: 12, color: c.textSecondary)),
                        ),
                        const SizedBox(width: 6),
                        FilledButton(
                          onPressed: _submitRule,
                          style: FilledButton.styleFrom(
                            backgroundColor: c.brandStrong,
                            foregroundColor: c.brandFg,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 8),
                            minimumSize: Size.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text('保存',
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Flexible(
              child: rules.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text('暂无定期订阅',
                            style:
                                TextStyle(fontSize: 13, color: c.textTertiary)),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: rules.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, idx) {
                        final r = rules[idx];
                        final cat = categories
                            .where((e) => e.id == r.categoryId)
                            .firstOrNull;
                        final isActive = r.status == 'active';
                        final subtitle = r.cycle == 'yearly'
                            ? '每年 ${r.billingMonth ?? 1}月${r.billingDay}日 · 约 ${formatMoneyPlain((r.amountCents / 12).round())}/月'
                            : '每月 ${r.billingDay} 日';

                        return Opacity(
                          opacity: isActive ? 1.0 : 0.55,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: c.canvas,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: c.surface,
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        r.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: c.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        subtitle,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: c.textTertiary,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                MoneyText(
                                  cents: r.amountCents,
                                  fontSize: 13.5,
                                  compact: true,
                                  color: c.textPrimary,
                                ),
                                const SizedBox(width: 8),
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => ref
                                      .read(databaseProvider)
                                      .toggleRecurringStatus(r.id, !isActive),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: isActive ? c.surface : c.brandSoft,
                                      borderRadius: BorderRadius.circular(8),
                                      border: isActive
                                          ? Border.all(color: c.border)
                                          : null,
                                    ),
                                    child: Text(
                                      isActive ? '暂停' : '启用',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: isActive
                                            ? c.textSecondary
                                            : c.brand,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _dropdownDecoration(WorthlyColors c) {
    return InputDecoration(
      filled: true,
      fillColor: c.surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
    );
  }
}

class _CompactField extends StatelessWidget {
  const _CompactField({
    required this.controller,
    required this.hint,
    this.keyboardType,
  });

  final TextEditingController controller;
  final String hint;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      style: TextStyle(
        fontSize: 12.5,
        color: c.textPrimary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(fontSize: 12, color: c.textTertiary),
        filled: true,
        fillColor: c.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
