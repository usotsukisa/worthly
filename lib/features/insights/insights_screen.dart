import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/database/app_database.dart';
import '../../core/domain/insights_engine.dart';
import '../../core/domain/wishlist_mapping_engine.dart';
import '../../core/theme/worthly_colors.dart';
import '../../core/utils/category_icons.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_format.dart';
import '../../providers/app_providers.dart';
import '../ledger/tx_detail_sheet.dart';
import '../recurring/recurring_sheet.dart';
import 'share_poster_sheet.dart';

class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});

  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  bool _includeFixed = false;
  int _wishSlideIndex = 0;
  final Set<String> _expandedFreqCats = {};

  Future<void> _toggleAvoidable(ExpenseSummaryItem item) async {
    final db = ref.read(databaseProvider);
    final nextStatus = item.isAvoidable ? 'normal' : 'avoidable';
    await db.setTransactionValueStatus(item.id, nextStatus);

    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    if (nextStatus == 'avoidable') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(milliseconds: 3000),
          behavior: SnackBarBehavior.floating,
          content: Row(
            children: [
              const Text('原因 ', style: TextStyle(fontSize: 12)),
              const SizedBox(width: 6),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: kRegretReasons.map((r) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          label: Text(r.label,
                              style: const TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            db.setTransactionRegretReason(item.id, r.key);
                            ScaffoldMessenger.of(context).hideCurrentSnackBar();
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final activeMonth = ref.watch(activeMonthProvider);
    final allTxs = ref.watch(transactionsStreamProvider).value ?? [];
    final categories = ref.watch(categoriesStreamProvider).value ?? [];
    final wishes = ref.watch(wishlistStreamProvider).value ?? [];
    final rules = ref.watch(recurringRulesStreamProvider).value ?? [];

    final catMap = {for (final cat in categories) cat.id: cat};
    final currentMonthKey = monthKeyOf(DateTime.now());
    final prevMonthKey = shiftMonthKey(activeMonth, -1);

    List<ExpenseSummaryItem> expensesOf(String mKey) {
      return allTxs
          .where((t) {
            if (t.type != 'expense' || t.valueStatus == 'refunded') {
              return false;
            }
            final dt = DateTime.fromMillisecondsSinceEpoch(t.occurredAt);
            return monthKeyOf(dt) == mKey;
          })
          .map((t) => ExpenseSummaryItem(
                id: t.id,
                categoryId: t.categoryId,
                amountCents: t.amountCents,
                occurredAtMs: t.occurredAt,
                valueStatus: t.valueStatus,
                note: t.note,
                recurringRuleId: t.recurringRuleId,
              ))
          .toList();
    }

    final monthExpenses = expensesOf(activeMonth);
    final prevExpenses = expensesOf(prevMonthKey);

    final totalExpense =
        monthExpenses.fold<int>(0, (s, e) => s + e.amountCents);
    final avoidableSum = monthExpenses
        .where((e) => e.isAvoidable)
        .fold<int>(0, (s, e) => s + e.amountCents);
    final prevAvoidableSum = prevExpenses
        .where((e) => e.isAvoidable)
        .fold<int>(0, (s, e) => s + e.amountCents);

    final activeWishCandidates = wishes
        .where((w) => w.status == 'active')
        .map((w) => WishCandidate(
              id: w.id,
              title: w.title,
              priceCents: w.priceCents,
              isPrimary: w.isPrimary,
            ))
        .toList();

    final mapping =
        WishlistMappingEngine.compute(avoidableSum, activeWishCandidates);
    final (:top5, :highFreq) = InsightsEngine.computeTopAndHighFreq(
      monthExpenses,
      includeFixed: _includeFixed,
    );
    final catSlices = InsightsEngine.computeCategoryBreakdown(monthExpenses);
    final recTotals = InsightsEngine.computeRecurringTotals(
      rules
          .map((r) => RecurringRateItem(
                cycle: r.cycle,
                amountCents: r.amountCents,
                status: r.status,
              ))
          .toList(),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
      children: [
        // Top Month Switcher + Share
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () {
                    setState(() => _wishSlideIndex = 0);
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
                  '${formatMonthLabel(activeMonth)}统计',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                IconButton(
                  onPressed: activeMonth == currentMonthKey
                      ? null
                      : () {
                          setState(() => _wishSlideIndex = 0);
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
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => showSharePosterDialog(
                context,
                monthKey: activeMonth,
                avoidableCents: avoidableSum,
                mapping: mapping,
              ),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.border),
                ),
                child: Text(
                  '分享',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: c.brand,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 1. Hero Wishlist Equivalence Card
        _HeroWishlistCard(
          monthKey: activeMonth,
          prevMonthKey: prevMonthKey,
          avoidableSum: avoidableSum,
          prevAvoidableSum: prevAvoidableSum,
          hasPrevData: prevExpenses.isNotEmpty,
          mapping: mapping,
          activeWishes: activeWishCandidates,
          slideIndex: _wishSlideIndex,
          onShiftSlide: (delta) =>
              setState(() => _wishSlideIndex += delta),
          onGoWishlist: () => ref.read(activeTabProvider.notifier).select(2),
        ),
        const SizedBox(height: 18),

        // 2. Top 5 Big Spends (1-Tap 不值)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '大额支出 Top 5',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: c.textSecondary,
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() => _includeFixed = !_includeFixed),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Text(
                    _includeFixed ? '已含固定' : '不含固定',
                    style: TextStyle(fontSize: 11.5, color: c.textTertiary),
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: top5.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text('本月暂无大额支出',
                        style: TextStyle(fontSize: 12.5, color: c.textTertiary)),
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < top5.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: c.border),
                      _TopSpendRow(
                        item: top5[i],
                        category: catMap[top5[i].categoryId],
                        onOpenDetail: () =>
                            showTransactionDetailDialog(context, top5[i].id),
                        onToggleAvoid: () => _toggleAvoidable(top5[i]),
                      ),
                    ],
                  ],
                ),
        ),

        // 3. High-Frequency Small Spends (Expandable Accordion)
        if (highFreq.isNotEmpty) ...[
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '高频小额',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.textSecondary,
                  ),
                ),
                Text(
                  '点击展开',
                  style: TextStyle(fontSize: 11.5, color: c.textTertiary),
                ),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < highFreq.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: c.border),
                  _HighFreqGroupTile(
                    group: highFreq[i],
                    category: catMap[highFreq[i].categoryId],
                    expanded: _expandedFreqCats.contains(highFreq[i].categoryId),
                    onToggleExpand: () {
                      setState(() {
                        final id = highFreq[i].categoryId;
                        if (!_expandedFreqCats.remove(id)) {
                          _expandedFreqCats.add(id);
                        }
                      });
                    },
                    onOpenDetail: (id) =>
                        showTransactionDetailDialog(context, id),
                    onToggleAvoid: _toggleAvoidable,
                  ),
                ],
              ],
            ),
          ),
        ],

        // 4. Category Breakdown
        if (catSlices.isNotEmpty) ...[
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              '支出分布',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: c.textSecondary,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.border),
            ),
            child: Column(
              children: catSlices.take(6).map((slice) {
                final cat = catMap[slice.categoryId];
                final pct = totalExpense > 0
                    ? (slice.totalCents / totalExpense)
                    : 0.0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 11),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            cat?.name ?? '其他',
                            style: TextStyle(
                                fontSize: 12.5, color: c.textPrimary),
                          ),
                          Text(
                            '${formatMoneyPlain(slice.totalCents)}  ${(pct * 100).round()}%',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: c.textSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          height: 4,
                          color: c.surfaceSubtle,
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: pct.clamp(0.03, 1.0),
                            child: Container(
                              color: c.brand.withValues(alpha: 0.78),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],

        // 5. Recurring & Subscriptions Annualized Strip
        const SizedBox(height: 16),
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => showRecurringSheet(context),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.border),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '定期与订阅 · ${recTotals.activeCount} 项',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '每月 ${formatMoneyPlain(recTotals.monthlyEquivalentCents)} · 折合每年 ${formatMoneyPlain(recTotals.annualizedCents)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: c.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                Icon(Icons.chevron_right_rounded,
                    size: 18, color: c.textTertiary),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroWishlistCard extends StatelessWidget {
  const _HeroWishlistCard({
    required this.monthKey,
    required this.prevMonthKey,
    required this.avoidableSum,
    required this.prevAvoidableSum,
    required this.hasPrevData,
    required this.mapping,
    required this.activeWishes,
    required this.slideIndex,
    required this.onShiftSlide,
    required this.onGoWishlist,
  });

  final String monthKey;
  final String prevMonthKey;
  final int avoidableSum;
  final int prevAvoidableSum;
  final bool hasPrevData;
  final WishlistMatchResult mapping;
  final List<WishCandidate> activeWishes;
  final int slideIndex;
  final ValueChanged<int> onShiftSlide;
  final VoidCallback onGoWishlist;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    Widget body;
    if (mapping.mode == MatchMode.noneMarked) {
      body = Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(
          '暂未标记「不值」支出，可在下方大额或高频明细中轻点标记',
          style: TextStyle(fontSize: 12, color: c.textSecondary),
        ),
      );
    } else if (mapping.mode == MatchMode.noWishlist) {
      body = Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('添加心愿后自动换算',
                style: TextStyle(fontSize: 12, color: c.textSecondary)),
            InkWell(
              onTap: onGoWishlist,
              child: Text(
                '去添加 ›',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.brand,
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      final count = mapping.allComparisons.length;
      final idx = count > 0 ? ((slideIndex % count) + count) % count : 0;
      final slide = mapping.allComparisons[idx];
      final pctNum = (slide.ratio * 100).round();
      final line = (mapping.mode == MatchMode.fullCoverCombo && idx == 0)
          ? '${mapping.coveredItems.map((w) => '${w.title} ${formatMoneyPlain(w.priceCents)}').join(' + ')}${mapping.remainderCents > 0 ? ' · 余 ${formatMoneyPlain(mapping.remainderCents)}' : ''}'
          : '${slide.item.title}（${formatMoneyPlain(slide.item.priceCents)}）的 ${pctNum >= 100 ? '${slide.ratio.toStringAsFixed(1)}×' : '$pctNum%'}';

      body = Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '等值于：$line',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                if (count > 1) ...[
                  const SizedBox(width: 6),
                  _SmallArrow(
                      icon: Icons.chevron_left_rounded,
                      onTap: () => onShiftSlide(-1)),
                  const SizedBox(width: 4),
                  _SmallArrow(
                      icon: Icons.chevron_right_rounded,
                      onTap: () => onShiftSlide(1)),
                ],
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Container(
                height: 6,
                color: c.surfaceSubtle,
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: slide.ratio.clamp(0.04, 1.0),
                  child: Container(color: c.avoidable),
                ),
              ),
            ),
          ],
        ),
      );
    }

    Widget? momWidget;
    if (hasPrevData && (avoidableSum > 0 || prevAvoidableSum > 0)) {
      final diff = avoidableSum - prevAvoidableSum;
      if (diff < 0) {
        final saved = -diff;
        final savedMap = WishlistMappingEngine.compute(saved, activeWishes);
        var anchor = '';
        if (savedMap.mode == MatchMode.fullCoverCombo &&
            savedMap.coveredItems.isNotEmpty) {
          anchor = ' · ≈ ${savedMap.coveredItems.first.title}';
        } else if (savedMap.mode == MatchMode.progressFill &&
            savedMap.focusItem != null) {
          anchor =
              ' · ≈ ${savedMap.focusItem!.title} ${(savedMap.progressRatio * 100).round()}%';
        }
        momWidget = Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: c.worthwhileSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '较${formatMonthLabel(prevMonthKey)}（${formatMoneyPlain(prevAvoidableSum)}） −${formatMoneyPlain(saved)}$anchor',
            style: TextStyle(
              fontSize: 11.5,
              color: c.worthwhile,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        );
      } else if (diff > 0) {
        momWidget = Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: c.canvas,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '较${formatMonthLabel(prevMonthKey)}（${formatMoneyPlain(prevAvoidableSum)}） +${formatMoneyPlain(diff)}',
            style: TextStyle(
              fontSize: 11.5,
              color: c.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        );
      }
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${formatMonthLabel(monthKey)}已标不值',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: c.textSecondary,
                ),
              ),
              MoneyText(
                cents: avoidableSum,
                fontSize: 26,
                color: avoidableSum > 0 ? c.avoidable : c.textPrimary,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: c.border),
          body,
          ?momWidget,
        ],
      ),
    );
  }
}

class _SmallArrow extends StatelessWidget {
  const _SmallArrow({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: c.surfaceSubtle,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 15, color: c.textSecondary),
      ),
    );
  }
}

class _TopSpendRow extends StatelessWidget {
  const _TopSpendRow({
    required this.item,
    required this.category,
    required this.onOpenDetail,
    required this.onToggleAvoid,
  });

  final ExpenseSummaryItem item;
  final CategoryRow? category;
  final VoidCallback onOpenDetail;
  final VoidCallback onToggleAvoid;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: onOpenDetail,
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: c.canvas,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      categoryIconData(category?.iconKey ?? 'dot'),
                      size: 14,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.note.isNotEmpty
                              ? item.note
                              : (category?.name ?? '消费'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          '${category?.name ?? ''}${item.isWorthwhile ? ' · 值得' : ''}',
                          style:
                              TextStyle(fontSize: 11, color: c.textTertiary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  MoneyText(
                    cents: item.amountCents,
                    fontSize: 13.5,
                    compact: true,
                    color: c.textPrimary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: onToggleAvoid,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: item.isAvoidable ? c.avoidable : c.surfaceSubtle,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '不值',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: item.isAvoidable ? Colors.white : c.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HighFreqGroupTile extends StatelessWidget {
  const _HighFreqGroupTile({
    required this.group,
    required this.category,
    required this.expanded,
    required this.onToggleExpand,
    required this.onOpenDetail,
    required this.onToggleAvoid,
  });

  final HighFreqCategoryGroup group;
  final CategoryRow? category;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final ValueChanged<String> onOpenDetail;
  final ValueChanged<ExpenseSummaryItem> onToggleAvoid;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      children: [
        InkWell(
          onTap: onToggleExpand,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: c.canvas,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    categoryIconData(category?.iconKey ?? 'dot'),
                    size: 14,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${category?.name ?? '其他'} · ${group.items.length} 笔',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: c.textPrimary,
                        ),
                      ),
                      if (group.avoidableCount > 0)
                        Text(
                          '已标不值 ${group.avoidableCount} 笔',
                          style: TextStyle(fontSize: 10.5, color: c.avoidable),
                        ),
                    ],
                  ),
                ),
                MoneyText(
                  cents: group.totalCents,
                  fontSize: 13.5,
                  compact: true,
                  color: c.textPrimary,
                ),
                const SizedBox(width: 6),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_down_rounded
                      : Icons.chevron_right_rounded,
                  size: 18,
                  color: c.textTertiary,
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          Container(
            color: c.canvas,
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
            child: Column(
              children: group.items.map((tx) {
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => onOpenDetail(tx.id),
                          child: Text(
                            '${tx.note.isNotEmpty ? tx.note : (category?.name ?? '')} · ${formatMoneyPlain(tx.amountCents)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: c.textSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => onToggleAvoid(tx),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: tx.isAvoidable ? c.avoidable : c.surface,
                            borderRadius: BorderRadius.circular(999),
                            border: tx.isAvoidable
                                ? null
                                : Border.all(color: c.border),
                          ),
                          child: Text(
                            '不值',
                            style: TextStyle(
                              fontSize: 11,
                              color: tx.isAvoidable
                                  ? Colors.white
                                  : c.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
      ],
    );
  }
}
