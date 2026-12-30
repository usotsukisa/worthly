import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worthly/app.dart';
import 'package:worthly/core/database/app_database.dart';
import 'package:worthly/features/insights/insights_screen.dart';
import 'package:worthly/features/shortcut/deep_link_parser.dart';
import 'package:worthly/features/shortcut/shortcut_confirm_sheet.dart';
import 'package:worthly/providers/app_providers.dart';

void main() {
  testWidgets(
      'Worthly MVP end-to-end: 4 tabs, Insights Top 5 toggle, and custom budget',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized(seedDemoIfEmpty: true);
    await db.updatePreferences(onboardingCompleted: true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const WorthlyApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Sample banner visible when demo dataset is loaded
    expect(find.text('当前为体验示例数据'), findsOneWidget);
    expect(find.text('清除示例'), findsOneWidget);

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

  testWidgets(
      'Fresh install starts clean with optional unset budget and shortcut flow',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const WorthlyApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Fresh install shows single-screen initialization with blank ledger default
    expect(find.text('空白账本开始'), findsOneWidget);
    expect(find.text('载入体验示例'), findsOneWidget);
    expect(find.text('暂不设置'), findsOneWidget);

    // Start immediately without setting budget or picking sample wishes
    await tester.tap(find.text('开始记账'));
    await tester.pumpAndSettle();

    // Landed in clean empty 4-tab shell with budget unset (0) and zero demo rows
    expect(find.text('账单'), findsOneWidget);
    expect(find.text('本月暂无记录'), findsOneWidget);
    expect(find.text('月度预算（可选） ›'), findsOneWidget);
    expect(find.text('当前为体验示例数据'), findsNothing);

    final prefs = await db.getPreferences();
    expect(prefs?.onboardingCompleted, isTrue);
    expect(prefs?.defaultMonthlyBudgetCents, 0);
    expect(await db.getActiveTransactions(), isEmpty);
    expect(await db.select(db.wishlistItems).get(), isEmpty);

    // Settings keeps system shortcut deep-linking transparent (no dev menu row)
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.text('快捷指令'), findsNothing);

    // Background deep-link confirmation still triggers seamlessly when invoked
    final parsed =
        DeepLinkParser.parse(Uri.parse(DeepLinkParser.sampleQuickAddUrl));
    expect(parsed, isA<QuickAddDeepLink>());
    showShortcutConfirmDialog(
      tester.element(find.byType(Scaffold).first),
      parsed as QuickAddDeepLink,
    );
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

  testWidgets('Sample demo initialization can be cleared in one tap',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const WorthlyApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Choose sample mode during initialization
    await tester.tap(find.text('载入体验示例'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('载入示例并体验'));
    await tester.pumpAndSettle();

    expect(find.text('当前为体验示例数据'), findsOneWidget);
    expect((await db.getActiveTransactions()).isNotEmpty, isTrue);

    // Clear sample data via Ledger top banner
    await tester.tap(find.text('清除示例'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除并开始'));
    await tester.pumpAndSettle();

    expect(find.text('当前为体验示例数据'), findsNothing);
    expect(find.text('本月暂无记录'), findsOneWidget);
    expect(await db.getActiveTransactions(), isEmpty);
    expect(await db.select(db.recurringRules).get(), isEmpty);
    expect(await db.select(db.wishlistItems).get(), isEmpty);

    // Confirm an auto-captured payment and verify timestamp/source/fingerprint preserved
    final paidAt = DateTime(2026, 12, 20, 9, 15);
    showShortcutConfirmDialog(
      tester.element(find.byType(Scaffold).first),
      QuickAddDeepLink(
        amountCents: 3200,
        note: '星巴克',
        categoryId: 'c_drink',
        type: 'expense',
        cycle: 'once',
        occurredAt: paidAt,
        source: 'auto_notification',
        externalFingerprint: 'fp_test_starbucks_3200',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认入账'));
    await tester.pumpAndSettle();
    expect(find.text('确认入账'), findsNothing);

    final saved = await db.getActiveTransactions();
    expect(saved.length, 1);
    expect(saved.first.source, 'auto_notification');
    expect(saved.first.occurredAt, paidAt.millisecondsSinceEpoch);
    expect(saved.first.externalFingerprint, 'fp_test_starbucks_3200');

    // Open transaction detail -> tap 编辑 -> update amount & note -> 保存
    await tester.tap(find.text('星巴克'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '45.5');
    await tester.enterText(find.byType(TextField).last, '星巴克双杯');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final edited = await db.getActiveTransactions();
    expect(edited.first.amountCents, 4550);
    expect(edited.first.note, '星巴克双杯');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });
}
