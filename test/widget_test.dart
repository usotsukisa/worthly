import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/app.dart';
import 'package:worthly/core/database/app_database.dart';
import 'package:worthly/features/insights/insights_screen.dart';
import 'package:worthly/providers/app_providers.dart';

void main() {
  testWidgets(
      'Worthly MVP end-to-end: 4 tabs, Insights Top 5 toggle, and custom budget',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized(seedDemoIfEmpty: true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const WorthlyApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 4 clean bottom nav tabs exist (no review homework tab)
    expect(find.text('账单'), findsOneWidget);
    expect(find.text('统计'), findsOneWidget);
    expect(find.text('心愿'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    expect(find.text('待复盘'), findsNothing);

    // Switch to 统计 tab and verify Top 5 + scroll down to 定期与订阅
    await tester.tap(find.text('统计'));
    await tester.pumpAndSettle();
    expect(find.text('大额支出 Top 5'), findsOneWidget);

    final insightsScrollable = find.descendant(
      of: find.byType(InsightsScreen),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.textContaining('定期与订阅'),
      250,
      scrollable: insightsScrollable,
      maxScrolls: 12,
    );
    expect(find.textContaining('定期与订阅'), findsOneWidget);

    // Switch to 我的 tab, open custom monthly budget dialog, enter custom ¥8,888, save
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('月度预算'));
    await tester.pumpAndSettle();
    expect(find.text('不设预算'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '8888');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final prefs = await db.getPreferences();
    expect(prefs?.defaultMonthlyBudgetCents, 888800);
    expect(find.text('¥8,888'), findsOneWidget);

    // Unmount widget tree and settle pending Drift stream timers before closing DB
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });

  testWidgets('Phase 2 end-to-end: 2-step onboarding and shortcut confirmation',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized(seedDemoIfEmpty: false);
    await db.updatePreferences(onboardingCompleted: false);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const WorthlyApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Step 1: Custom monthly budget
    expect(find.text('设置月度预算'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '5500');
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    // Step 2: Wishlist template selection
    expect(find.text('选 1~2 个想买的心愿'), findsOneWidget);
    await tester.tap(find.text('开始使用'));
    await tester.pumpAndSettle();

    // Landed in main 4-tab shell with budget ¥5,500 and 1 active wish
    expect(find.text('账单'), findsOneWidget);
    final prefs = await db.getPreferences();
    expect(prefs?.onboardingCompleted, isTrue);
    expect(prefs?.defaultMonthlyBudgetCents, 550000);
    final wishes = await db.select(db.wishlistItems).get();
    expect(wishes.length, 1);

    // Open Settings -> 快捷指令 -> 模拟唤起 -> 确认入账
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('快捷指令'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('模拟唤起'));
    await tester.pumpAndSettle();
    expect(find.text('确认入账'), findsOneWidget);

    await tester.tap(find.text('确认入账'));
    await tester.pumpAndSettle();

    final txs = await db.getActiveTransactions();
    expect(txs.any((t) => t.source == 'shortcut' && t.amountCents == 1850),
        isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });
}
