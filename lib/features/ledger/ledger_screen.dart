import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/database/app_database.dart';
import '../../core/domain/magnitude_scale_engine.dart';
import '../../core/domain/treemap_layout_engine.dart';
import '../../core/theme/worthly_colors.dart';
import '../../core/utils/category_icons.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_format.dart';
import '../../providers/app_providers.dart';
import '../settings/budget_dialog.dart';
import 'tx_detail_sheet.dart';

class LedgerScreen extends ConsumerStatefulWidget {
  const LedgerScreen({super.key});

  @override
  ConsumerState<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends ConsumerState<LedgerScreen> {
  bool _isTreemap = false;
  bool _onlyAvoidable = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final activeMonth = ref.watch(activeMonthProvider);
    final allTxs = ref.watch(transactionsStreamProvider).value ?? [];
    final categories = ref.watch(categoriesStreamProvider).value ?? [];
    final prefs = ref.watch(preferencesStreamProvider).value;
    final budgetCents = prefs?.defaultMonthlyBudgetCents ?? 0;
    final hasSampleData =
        allTxs.any((t) => t.id == AppDatabase.sampleSeedTransactionId);

    final catMap = {for (final cat in categories) cat.id: cat};
    final monthTxs = allTxs.where((t) {
      final dt = DateTime.fromMillisecondsSinceEpoch(t.occurredAt);
      return monthKeyOf(dt) == activeMonth;
    }).toList();

    final activeExpenses = monthTxs
        .where((t) => t.type == 'expense' && t.valueStatus != 'refunded')
        .toList();
    final totalExpense =
        activeExpenses.fold<int>(0, (s, t) => s + t.amountCents);
    final totalIncome = monthTxs
        .where((t) => t.type == 'income')
        .fold<int>(0, (s, t) => s + t.amountCents);

    var normalSum = 0;
    var worthSum = 0;
    var avoidSum = 0;
    for (final tx in activeExpenses) {
      if (tx.valueStatus == 'avoidable') {
        avoidSum += tx.amountCents;
      } else if (tx.valueStatus == 'worthwhile') {
        worthSum += tx.amountCents;
      } else {
        normalSum += tx.amountCents;
      }
    }

    if (avoidSum == 0 && _onlyAvoidable) {
      _onlyAvoidable = false;
    }

    final visibleTxs = _onlyAvoidable
        ? monthTxs
            .where((t) => t.type == 'expense' && t.valueStatus == 'avoidable')
            .toList()
        : monthTxs;

    final remainCents = budgetCents - totalExpense;
    final currentMonthKey = monthKeyOf(DateTime.now());

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
      children: [
        if (hasSampleData) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.border),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '当前为体验示例数据',
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _confirmClearSampleData(context),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(
                      '清除示例',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: c.brand,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Borderless Month Header + Inline List/Area Toggle
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () {
                    setState(() => _onlyAvoidable = false);
                    ref.read(activeMonthProvider.notifier).shift(-1);
                  },
                  icon: Icon(Icons.chevron_left_rounded,
                      size: 20, color: c.textSecondary),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                ),
                Text(
                  '${formatMonthLabel(activeMonth)}支出',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: c.textSecondary,
                  ),
                ),
                IconButton(
                  onPressed: activeMonth == currentMonthKey
                      ? null
                      : () {
                          setState(() => _onlyAvoidable = false);
                          ref.read(activeMonthProvider.notifier).shift(1);
                        },
                  icon: Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: activeMonth == currentMonthKey
                        ? c.textTertiary.withValues(alpha: 0.35)
                        : c.textSecondary,
                  ),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: c.surfaceSubtle,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  _ViewPill(
                    label: '列表',
                    active: !_isTreemap,
                    onTap: () => setState(() => _isTreemap = false),
                  ),
                  _ViewPill(
                    label: '面积',
                    active: _isTreemap,
                    onTap: () => setState(() => _isTreemap = true),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // Large Tabular Total
        MoneyText(
          cents: totalExpense,
          fontSize: 34,
          fontWeight: FontWeight.w600,
          color: c.textPrimary,
        ),
        const SizedBox(height: 12),

        // 5px Proportional Structure Bar
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 5,
            child: totalExpense > 0
                ? Row(
                    children: [
                      if (normalSum > 0)
                        Expanded(
                          flex: normalSum,
                          child: Container(
                            color: c.normal.withValues(alpha: 0.72),
                          ),
                        ),
                      if (worthSum > 0)
                        Expanded(
                          flex: worthSum,
                          child: Container(color: c.worthwhile),
                        ),
                      if (avoidSum > 0)
                        Expanded(
                          flex: avoidSum,
                          child: Container(color: c.avoidable),
                        ),
                    ],
                  )
                : Container(color: c.surfaceSubtle),
          ),
        ),
        const SizedBox(height: 10),

        // Single Clean Meta Line: Optional Budget + In-Place Avoidable Filter
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => showCustomBudgetDialog(
                context,
                ref,
                currentBudgetCents: budgetCents,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  budgetCents > 0
                      ? (remainCents >= 0
                          ? '预算余 ${formatMoneyPlain(remainCents)} ›'
                          : '超预算 ${formatMoneyPlain(-remainCents)} ›')
                      : '月度预算（可选） ›',
                  style: TextStyle(
                    fontSize: 12,
                    color: budgetCents <= 0
                        ? c.textTertiary
                        : (remainCents < 0 ? c.avoidable : c.textSecondary),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            if (avoidSum > 0)
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => setState(() => _onlyAvoidable = !_onlyAvoidable),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color:
                        _onlyAvoidable ? c.avoidableSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: c.avoidable,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '不值 ${formatMoneyPlain(avoidSum)}${_onlyAvoidable ? ' ✕' : ''}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: _onlyAvoidable
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: _onlyAvoidable ? c.avoidable : c.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              Text(
                '收入 ${formatMoneyPlain(totalIncome)}',
                style: TextStyle(
                  fontSize: 12,
                  color: c.textTertiary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),

        if (_isTreemap)
          _StrictLinearTreemapCard(
            expenses: activeExpenses,
            catMap: catMap,
          )
        else if (visibleTxs.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 44),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.border),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '本月暂无记录',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '点底部 + 记一笔，或在「我的」导入微信 / 支付宝账单',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: c.textTertiary),
                ),
              ],
            ),
          )
        else
          ..._buildDayGroups(context, visibleTxs, catMap, budgetCents),
      ],
    );
  }

  Future<void> _confirmClearSampleData(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final c = ctx.colors;
        return AlertDialog(
          backgroundColor: c.surface,
          title: Text('清除体验示例数据',
              style: TextStyle(fontSize: 16, color: c.textPrimary)),
          content: Text(
            '将清空当前示例账单、定期规则与示例心愿，恢复干净的空白账本。',
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('取消', style: TextStyle(color: c.textSecondary)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text('清除并开始', style: TextStyle(color: c.brand)),
            ),
          ],
        );
      },
    );
    if (ok != true) return;
    await ref.read(databaseProvider).clearAllUserData(resetBudget: true);
    if (!mounted) return;
    messenger.showSnackBar(
      const SnackBar(
        content: Text('已清除示例数据'),
        duration: Duration(milliseconds: 1400),
      ),
    );
  }

  List<Widget> _buildDayGroups(
    BuildContext context,
    List<TransactionRow> txs,
    Map<String, CategoryRow> catMap,
    int budgetCents,
  ) {
    final c = context.colors;
    final grouped = <String, List<TransactionRow>>{};
    for (final tx in txs) {
      final dt = DateTime.fromMillisecondsSinceEpoch(tx.occurredAt);
      final dk = dayKeyOf(dt);
      grouped.putIfAbsent(dk, () => []).add(tx);
    }

    return grouped.entries.map((entry) {
      final items = entry.value;
      final firstDt = DateTime.fromMillisecondsSinceEpoch(items.first.occurredAt);
      final dayExpense = items
          .where((t) => t.type == 'expense' && t.valueStatus != 'refunded')
          .fold<int>(0, (s, t) => s + t.amountCents);

      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Borderless Day Header
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    formatDayHeader(firstDt),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: c.textTertiary,
                    ),
                  ),
                  if (dayExpense > 0)
                    Text(
                      formatMoneyPlain(dayExpense),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: c.textTertiary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ),
            // Pure White Day Card
            Container(
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: c.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: c.border),
                    _LedgerRow(
                      tx: items[i],
                      category: catMap[items[i].categoryId],
                      budgetCents: budgetCents,
                      onTap: () =>
                          showTransactionDetailDialog(context, items[i].id),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }).toList();
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({
    required this.tx,
    required this.category,
    required this.budgetCents,
    required this.onTap,
  });

  final TransactionRow tx;
  final CategoryRow? category;
  final int budgetCents;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isIncome = tx.type == 'income';
    final isRefunded = tx.valueStatus == 'refunded';
    final scale = (isIncome || isRefunded)
        ? null
        : MagnitudeScaleEngine.computeScale(
            tx.amountCents,
            monthlyBudgetCents: budgetCents,
          );

    final barColor = switch (tx.valueStatus) {
      'avoidable' => c.avoidable,
      'worthwhile' => c.worthwhile,
      _ => c.normal.withValues(alpha: (scale?.overScale ?? false) ? 0.92 : 0.46),
    };

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: c.canvas,
                shape: BoxShape.circle,
              ),
              child: Icon(
                categoryIconData(category?.iconKey ?? 'dot'),
                size: 15,
                color: c.textSecondary,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                tx.note.isNotEmpty
                                    ? tx.note
                                    : (category?.name ?? '支出'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: isRefunded
                                      ? c.textTertiary
                                      : c.textPrimary,
                                  decoration: isRefunded
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                            ),
                            if (tx.recurringRuleId != null) ...[
                              const SizedBox(width: 6),
                              Text(
                                '定期',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: c.textTertiary,
                                ),
                              ),
                            ],
                            if (tx.valueStatus == 'avoidable' ||
                                tx.valueStatus == 'worthwhile') ...[
                              const SizedBox(width: 6),
                              Container(
                                width: 5.5,
                                height: 5.5,
                                decoration: BoxDecoration(
                                  color: tx.valueStatus == 'avoidable'
                                      ? c.avoidable
                                      : c.worthwhile,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      MoneyText(
                        cents: tx.amountCents,
                        fontSize: 14,
                        fontWeight: (scale?.overScale ?? false)
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: isRefunded
                            ? c.textTertiary
                            : (isIncome ? c.worthwhile : c.textPrimary),
                        sign: isIncome ? '+' : '',
                        compact: true,
                        lineThrough: isRefunded,
                      ),
                    ],
                  ),
                  if (scale != null) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: scale.ratio,
                        child: Container(
                          height: scale.overScale ? 3.5 : 2.0,
                          decoration: BoxDecoration(
                            color: barColor,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ] else if (isRefunded) ...[
                    const SizedBox(height: 4),
                    Text(
                      '已退款',
                      style: TextStyle(fontSize: 10.5, color: c.textTertiary),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ViewPill extends StatelessWidget {
  const _ViewPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
        decoration: BoxDecoration(
          color: active ? c.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: active ? c.textPrimary : c.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _StrictLinearTreemapCard extends StatelessWidget {
  const _StrictLinearTreemapCard({
    required this.expenses,
    required this.catMap,
  });

  final List<TransactionRow> expenses;
  final Map<String, CategoryRow> catMap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (expenses.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 48),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(18),
        ),
        alignment: Alignment.center,
        child: Text('本月暂无支出', style: TextStyle(fontSize: 13, color: c.textTertiary)),
      );
    }

    final byCat = <String, ({int sum, int avoid})>{};
    for (final tx in expenses) {
      final prev = byCat[tx.categoryId] ?? (sum: 0, avoid: 0);
      byCat[tx.categoryId] = (
        sum: prev.sum + tx.amountCents,
        avoid: prev.avoid + (tx.valueStatus == 'avoidable' ? tx.amountCents : 0),
      );
    }
    final total = expenses.fold<int>(0, (s, t) => s + t.amountCents);
    final nodes = byCat.entries
        .map((e) => TreemapNode(
              id: e.key,
              label: catMap[e.key]?.name ?? '其他',
              value: e.value.sum.toDouble(),
              avoidableValue: e.value.avoid.toDouble(),
            ))
        .toList();

    const palette = [
      Color(0xFF1E3A5F),
      Color(0xFF2E507B),
      Color(0xFF466992),
      Color(0xFF5F82A8),
      Color(0xFF7898BA),
      Color(0xFF90ACC9),
    ];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.border),
      ),
      child: SizedBox(
        height: 360,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final tiles = TreemapLayoutEngine.layout(
              nodes,
              Rect.fromLTWH(0, 0, constraints.maxWidth, constraints.maxHeight),
            );
            return Stack(
              children: [
                for (var i = 0; i < tiles.length; i++)
                  Positioned(
                    left: tiles[i].rect.left + 2,
                    top: tiles[i].rect.top + 2,
                    width: (tiles[i].rect.width - 4).clamp(0, double.infinity),
                    height: (tiles[i].rect.height - 4).clamp(0, double.infinity),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: tiles[i].node.avoidableValue >
                                tiles[i].node.value * 0.45
                            ? c.avoidable
                            : palette[i % palette.length],
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: tiles[i].rect.width > 74 && tiles[i].rect.height > 54
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  tiles[i].node.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: Color(0xFFF7FAFD),
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      formatMoneyPlain(
                                          tiles[i].node.value.round()),
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFFF7FAFD),
                                        fontFeatures: [
                                          FontFeature.tabularFigures()
                                        ],
                                      ),
                                    ),
                                    Text(
                                      '${((tiles[i].node.value / total) * 100).round()}%',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: const Color(0xFFF7FAFD)
                                            .withValues(alpha: 0.78),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures()
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            )
                          : Text(
                              tiles[i].node.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                color: Color(0xFFF7FAFD),
                              ),
                            ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
