class ExpenseSummaryItem {
  const ExpenseSummaryItem({
    required this.id,
    required this.categoryId,
    required this.amountCents,
    required this.occurredAtMs,
    required this.valueStatus,
    required this.note,
    this.recurringRuleId,
  });

  final String id;
  final String categoryId;
  final int amountCents;
  final int occurredAtMs;
  final String valueStatus;
  final String note;
  final String? recurringRuleId;

  bool get isAvoidable => valueStatus == 'avoidable';
  bool get isWorthwhile => valueStatus == 'worthwhile';
  bool get isRecurring => recurringRuleId != null;
}

class HighFreqCategoryGroup {
  const HighFreqCategoryGroup({
    required this.categoryId,
    required this.items,
    required this.totalCents,
    required this.avoidableCount,
  });

  final String categoryId;
  final List<ExpenseSummaryItem> items;
  final int totalCents;
  final int avoidableCount;
}

class RecurringSummaryTotals {
  const RecurringSummaryTotals({
    required this.activeCount,
    required this.monthlyEquivalentCents,
    required this.annualizedCents,
  });

  final int activeCount;
  final int monthlyEquivalentCents;
  final int annualizedCents;
}

class RecurringRateItem {
  const RecurringRateItem({
    required this.cycle,
    required this.amountCents,
    required this.status,
  });

  final String cycle; // monthly | yearly
  final int amountCents;
  final String status; // active | paused
}

class CategorySpendSlice {
  const CategorySpendSlice({
    required this.categoryId,
    required this.totalCents,
    required this.avoidableCents,
    required this.count,
  });

  final String categoryId;
  final int totalCents;
  final int avoidableCents;
  final int count;
}

class InsightsEngine {
  const InsightsEngine._();

  static const int highFreqMaxSingleCents = 15000; // < ¥150

  /// Computes Top 5 largest expenses (optionally excluding recurring fixed bills)
  /// and high-frequency small expense groups (>= 2 transactions under ¥150).
  static ({
    List<ExpenseSummaryItem> top5,
    List<HighFreqCategoryGroup> highFreq,
  }) computeTopAndHighFreq(
    List<ExpenseSummaryItem> monthExpenses, {
    bool includeFixed = false,
  }) {
    final topCandidates = includeFixed
        ? List<ExpenseSummaryItem>.from(monthExpenses)
        : monthExpenses.where((e) => !e.isRecurring).toList();
    topCandidates.sort((a, b) => b.amountCents.compareTo(a.amountCents));
    final top5 = topCandidates.take(5).toList();

    final smallByCat = <String, List<ExpenseSummaryItem>>{};
    for (final tx in monthExpenses) {
      if (tx.isRecurring || tx.amountCents >= highFreqMaxSingleCents) continue;
      smallByCat.putIfAbsent(tx.categoryId, () => []).add(tx);
    }

    final highFreq = <HighFreqCategoryGroup>[];
    for (final entry in smallByCat.entries) {
      if (entry.value.length < 2) continue;
      final sorted = List<ExpenseSummaryItem>.from(entry.value)
        ..sort((a, b) => b.occurredAtMs.compareTo(a.occurredAtMs));
      final total = sorted.fold<int>(0, (s, x) => s + x.amountCents);
      final avoidCnt = sorted.where((x) => x.isAvoidable).length;
      highFreq.add(HighFreqCategoryGroup(
        categoryId: entry.key,
        items: sorted,
        totalCents: total,
        avoidableCount: avoidCnt,
      ));
    }
    highFreq.sort((a, b) {
      final byCount = b.items.length.compareTo(a.items.length);
      if (byCount != 0) return byCount;
      return b.totalCents.compareTo(a.totalCents);
    });

    return (top5: top5, highFreq: highFreq);
  }

  static List<CategorySpendSlice> computeCategoryBreakdown(
    List<ExpenseSummaryItem> monthExpenses,
  ) {
    final map = <String, ({int total, int avoid, int count})>{};
    for (final tx in monthExpenses) {
      final prev = map[tx.categoryId] ?? (total: 0, avoid: 0, count: 0);
      map[tx.categoryId] = (
        total: prev.total + tx.amountCents,
        avoid: prev.avoid + (tx.isAvoidable ? tx.amountCents : 0),
        count: prev.count + 1,
      );
    }
    final list = map.entries
        .map((e) => CategorySpendSlice(
              categoryId: e.key,
              totalCents: e.value.total,
              avoidableCents: e.value.avoid,
              count: e.value.count,
            ))
        .toList()
      ..sort((a, b) => b.totalCents.compareTo(a.totalCents));
    return list;
  }

  static RecurringSummaryTotals computeRecurringTotals(
    List<RecurringRateItem> rules,
  ) {
    var activeCount = 0;
    var monthlyCents = 0;
    var annualCents = 0;
    for (final r in rules) {
      if (r.status != 'active') continue;
      activeCount++;
      if (r.cycle == 'yearly') {
        annualCents += r.amountCents;
        monthlyCents += (r.amountCents / 12).round();
      } else {
        monthlyCents += r.amountCents;
        annualCents += r.amountCents * 12;
      }
    }
    return RecurringSummaryTotals(
      activeCount: activeCount,
      monthlyEquivalentCents: monthlyCents,
      annualizedCents: annualCents,
    );
  }
}
