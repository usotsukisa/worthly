import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/core/domain/insights_engine.dart';
import 'package:worthly/core/domain/magnitude_scale_engine.dart';
import 'package:worthly/core/domain/quick_expression_parser.dart';
import 'package:worthly/core/domain/treemap_layout_engine.dart';
import 'package:worthly/core/domain/wishlist_mapping_engine.dart';
import 'package:worthly/core/utils/date_utils.dart';

void main() {
  group('MagnitudeScaleEngine', () {
    test('uses custom budget and falls back cleanly when budget is 0', () {
      expect(MagnitudeScaleEngine.fullScaleCents(600000), 72000); // ¥720
      expect(MagnitudeScaleEngine.fullScaleCents(880000), 105600); // ¥1,056
      expect(MagnitudeScaleEngine.fullScaleCents(0), 60000); // ¥600 fallback

      final sLow = MagnitudeScaleEngine.computeScale(1800, monthlyBudgetCents: 600000);
      final sMid = MagnitudeScaleEngine.computeScale(30000, monthlyBudgetCents: 600000);
      final sHigh = MagnitudeScaleEngine.computeScale(120000, monthlyBudgetCents: 600000);

      expect(sLow.ratio, lessThan(sMid.ratio));
      expect(sMid.ratio, lessThan(sHigh.ratio));
      expect(sHigh.ratio, 1.0);
      expect(sHigh.overScale, isTrue);
      expect(sLow.overScale, isFalse);
    });

    test('computes 4 adaptive sensory tiers', () {
      final tiers = [2000, 8000, 25000, 70000]
          .map((a) => MagnitudeScaleEngine.computeSensoryTier(
                a,
                monthlyBudgetCents: 600000,
              ).level)
          .toList();
      expect(tiers, [1, 2, 3, 4]);

      // Unset budget (0) uses ¥200 sensory anchor -> ¥250 is tier 3
      expect(
        MagnitudeScaleEngine.computeSensoryTier(25000, monthlyBudgetCents: 0)
            .level,
        3,
      );
    });
  });

  group('WishlistMappingEngine', () {
    const wishes = [
      WishCandidate(id: 'w1', title: 'Keyboard', priceCents: 69900, isPrimary: true),
      WishCandidate(id: 'w2', title: 'AirPods', priceCents: 129900, isPrimary: false),
      WishCandidate(id: 'w3', title: 'Trip', priceCents: 520000, isPrimary: false),
    ];

    test('handles noneMarked and noWishlist', () {
      expect(WishlistMappingEngine.compute(0, wishes).mode, MatchMode.noneMarked);
      expect(WishlistMappingEngine.compute(50000, const []).mode, MatchMode.noWishlist);
    });

    test('handles progressFill and skips ultra-expensive primary (<5%)', () {
      final res = WishlistMappingEngine.compute(35000, wishes);
      expect(res.mode, MatchMode.progressFill);
      expect(res.focusItem?.id, 'w1');
      expect(res.progressRatio, closeTo(35000 / 69900, 0.001));

      const bigPrimary = [
        WishCandidate(id: 'car', title: 'Car', priceCents: 20000000, isPrimary: true),
        WishCandidate(id: 'kb', title: 'Keyboard', priceCents: 69900, isPrimary: false),
      ];
      final res2 = WishlistMappingEngine.compute(42000, bigPrimary);
      expect(res2.mode, MatchMode.progressFill);
      expect(res2.focusItem?.id, 'kb');
      expect(res2.allComparisons.first.item.id, 'car');
    });

    test('handles fullCoverCombo with primary priority and remainder', () {
      final res = WishlistMappingEngine.compute(72400, wishes);
      expect(res.mode, MatchMode.fullCoverCombo);
      expect(res.coveredItems.map((e) => e.id), ['w1']);
      expect(res.remainderCents, 2500);
      expect(res.focusItem?.id, 'w2');
    });
  });

  group('InsightsEngine', () {
    test('computes Top 5 (fixed toggle) and High-Frequency small spends', () {
      const items = [
        ExpenseSummaryItem(
          id: '1',
          categoryId: 'c_housing',
          amountCents: 220000,
          occurredAtMs: 100,
          valueStatus: 'normal',
          note: '房租',
          recurringRuleId: 'r_rent',
        ),
        ExpenseSummaryItem(
          id: '2',
          categoryId: 'c_tech',
          amountCents: 44900,
          occurredAtMs: 90,
          valueStatus: 'normal',
          note: '键帽',
        ),
        ExpenseSummaryItem(
          id: '3',
          categoryId: 'c_drink',
          amountCents: 1900,
          occurredAtMs: 80,
          valueStatus: 'normal',
          note: '拿铁',
        ),
        ExpenseSummaryItem(
          id: '4',
          categoryId: 'c_drink',
          amountCents: 2600,
          occurredAtMs: 70,
          valueStatus: 'avoidable',
          note: '奶茶',
        ),
      ];

      final excl = InsightsEngine.computeTopAndHighFreq(items, includeFixed: false);
      expect(excl.top5.first.id, '2');
      expect(excl.highFreq.length, 1);
      expect(excl.highFreq.first.items.length, 2);
      expect(excl.highFreq.first.avoidableCount, 1);

      final incl = InsightsEngine.computeTopAndHighFreq(items, includeFixed: true);
      expect(incl.top5.first.id, '1');
    });

    test('computes recurring monthly equivalent and annualized totals', () {
      final totals = InsightsEngine.computeRecurringTotals(const [
        RecurringRateItem(cycle: 'monthly', amountCents: 220000, status: 'active'),
        RecurringRateItem(cycle: 'monthly', amountCents: 3800, status: 'active'),
        RecurringRateItem(cycle: 'yearly', amountCents: 24000, status: 'active'),
        RecurringRateItem(cycle: 'monthly', amountCents: 9900, status: 'paused'),
      ]);
      expect(totals.activeCount, 3);
      expect(totals.monthlyEquivalentCents, 225800);
      expect(totals.annualizedCents, 2709600);
    });
  });

  group('QuickExpressionParser & Treemap & DateUtils', () {
    test('evaluates arithmetic expressions accurately in integer cents', () {
      expect(QuickExpressionParser.evalExprToCents('38.5+12.5'), 5100);
      expect(QuickExpressionParser.evalExprToCents('100-23.4'), 7660);
      expect(QuickExpressionParser.evalExprToCents(''), 0);
    });

    test('parses multi-expense Chinese sentence with recurring cycle detection', () {
      final ref = DateTime(2026, 12, 29, 15, 0);
      final drafts = QuickExpressionParser.parseNaturalSentence(
        '早上拿铁 19，昨天午饭牛肉面 32，每月云盘会员 38',
        now: ref,
      );
      expect(drafts.length, 3);
      expect(drafts[0].categoryId, 'c_drink');
      expect(drafts[0].amountCents, 1900);
      expect(drafts[1].occurredAt.day, 28);
      expect(drafts[2].cycle, 'monthly');
      expect(drafts[2].categoryId, 'c_comm');
    });

    test('Treemap conserves total bounding area strictly', () {
      final tiles = TreemapLayoutEngine.layout(
        const [
          TreemapNode(id: 'a', label: 'A', value: 600, avoidableValue: 0),
          TreemapNode(id: 'b', label: 'B', value: 300, avoidableValue: 200),
          TreemapNode(id: 'c', label: 'C', value: 100, avoidableValue: 0),
        ],
        const Rect.fromLTWH(0, 0, 300, 200),
      );
      final areaSum =
          tiles.fold<double>(0, (s, t) => s + t.rect.width * t.rect.height);
      expect(areaSum, closeTo(60000, 0.01));
    });

    test('clamps billing day 31 in February accurately', () {
      final feb2026 = clampBillingDate(2026, 2, 31);
      final feb2028 = clampBillingDate(2028, 2, 31);
      expect(feb2026.day, 28);
      expect(feb2028.day, 29);
    });
  });
}
