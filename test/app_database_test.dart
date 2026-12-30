import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/core/database/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized(seedDemoIfEmpty: false);
  });

  tearDown(() async {
    await db.close();
  });

  test('idempotent recurring engine generates due bills once and clamps day 31',
      () async {
    // Create a monthly rule starting Jan 31, 2026 with billingDay = 31
    final ruleId = newUuidV7();
    final start = DateTime(2026, 1, 31, 9, 0).millisecondsSinceEpoch;
    await db.into(db.recurringRules).insert(
          RecurringRulesCompanion.insert(
            id: ruleId,
            title: '云服务订阅',
            amountCents: 6800,
            categoryId: 'c_comm',
            billingDay: 31,
            startedAt: start,
            updatedAt: start,
          ),
        );

    final firstRun =
        await db.syncDueRecurringTransactions(now: DateTime(2026, 3, 15));
    expect(firstRun, 2); // Jan 31 + Feb 28

    // Second run must be strictly idempotent (0 duplicates)
    final secondRun =
        await db.syncDueRecurringTransactions(now: DateTime(2026, 3, 15));
    expect(secondRun, 0);

    final txs = await db.select(db.transactions).get();
    expect(txs.length, 2);
    expect(txs.map((e) => e.billingPeriod).toSet(), {'2026-01', '2026-02'});

    // Changing rule amount must NOT mutate historical generated transactions
    await db.updateRecurringAmount(ruleId, 8800);
    final thirdRun =
        await db.syncDueRecurringTransactions(now: DateTime(2026, 3, 31));
    expect(thirdRun, 1); // Mar 31 generated with new amount 8800

    final after = await db.select(db.transactions).get();
    final febTx = after.firstWhere((t) => t.billingPeriod == '2026-02');
    final marTx = after.firstWhere((t) => t.billingPeriod == '2026-03');
    expect(febTx.amountCents, 6800);
    expect(marTx.amountCents, 8800);
  });

  test('wishlist fulfillment atomically creates expense and updates wish',
      () async {
    final wishId = await db.addWishlistItem(
      title: 'Keychron 键盘',
      priceCents: 69900,
      isPrimary: true,
    );
    final txId = await db.fulfillWishlistItem(
      wishId: wishId,
      actualPaidCents: 65900,
    );

    final wish = await (db.select(db.wishlistItems)
          ..where((t) => t.id.equals(wishId)))
        .getSingle();
    final tx = await (db.select(db.transactions)
          ..where((t) => t.id.equals(txId)))
        .getSingle();

    expect(wish.status, 'fulfilled');
    expect(tx.amountCents, 65900);
    expect(tx.wishlistItemId, wishId);
    expect(tx.valueStatus, 'normal');
  });

  test('custom monthly budget supports arbitrary amount and 0 (unset)',
      () async {
    await db.updatePreferences(defaultMonthlyBudgetCents: 888850);
    var prefs = await db.watchPreferences().first;
    expect(prefs.defaultMonthlyBudgetCents, 888850);

    await db.updatePreferences(defaultMonthlyBudgetCents: 0);
    prefs = await db.watchPreferences().first;
    expect(prefs.defaultMonthlyBudgetCents, 0);
  });

  test('updateTransaction edits amount, category, note, and occurredAt',
      () async {
    final originalDate = DateTime(2026, 12, 10, 12, 0);
    final newDate = DateTime(2026, 12, 18, 19, 30);
    final txId = await db.addTransaction(
      type: 'expense',
      amountCents: 2500,
      categoryId: 'c_food',
      occurredAt: originalDate,
      note: '原备注',
    );

    await db.updateTransaction(
      txId: txId,
      amountCents: 3850,
      categoryId: 'c_drink',
      note: '改后备注',
      occurredAt: newDate,
    );

    final updated = await (db.select(db.transactions)
          ..where((t) => t.id.equals(txId)))
        .getSingle();
    expect(updated.amountCents, 3850);
    expect(updated.categoryId, 'c_drink');
    expect(updated.note, '改后备注');
    expect(updated.occurredAt, newDate.millisecondsSinceEpoch);
  });

  test('updateWishlistItem and softDeleteWishlistItem mutate wishes cleanly',
      () async {
    final wishId = await db.addWishlistItem(
      title: '旧心愿',
      priceCents: 50000,
      isPrimary: false,
    );

    await db.updateWishlistItem(
      wishId: wishId,
      title: '新心愿',
      priceCents: 89900,
      isPrimary: true,
    );
    var wish = await (db.select(db.wishlistItems)
          ..where((t) => t.id.equals(wishId)))
        .getSingle();
    expect(wish.title, '新心愿');
    expect(wish.priceCents, 89900);
    expect(wish.isPrimary, isTrue);

    await db.softDeleteWishlistItem(wishId);
    wish = await (db.select(db.wishlistItems)
          ..where((t) => t.id.equals(wishId)))
        .getSingle();
    expect(wish.deletedAt, isNotNull);
    expect(wish.isPrimary, isFalse);
  });
}
