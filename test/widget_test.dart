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
}
