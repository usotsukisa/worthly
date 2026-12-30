import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/core/database/app_database.dart';
import 'package:worthly/features/backup/data_backup_service.dart';
import 'package:worthly/features/sync_account/sync_engine.dart';

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  group('DataBackupService', () {
    test('exports full JSON, wipes DB, and restores exact cents and preferences',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized(seedDemoIfEmpty: true);
      addTearDown(db.close);

      await db.updatePreferences(defaultMonthlyBudgetCents: 912345);
      final beforeTxs = await db.getActiveTransactions();
      final beforeWishes = await db.select(db.wishlistItems).get();

      final jsonStr = await DataBackupService.exportFullJson(db);
      await db.clearAllUserData();
      expect(await db.getActiveTransactions(), isEmpty);

      final res = await DataBackupService.restoreFromJson(db, jsonStr);
      expect(res.transactionsMerged, beforeTxs.length);
      expect(res.wishesMerged, beforeWishes.length);

      final afterTxs = await db.getActiveTransactions();
      expect(afterTxs.length, beforeTxs.length);
      final prefs = await db.getPreferences();
      expect(prefs?.defaultMonthlyBudgetCents, 912345);
    });

    test('exports UTF-8 BOM CSV escaping commas and quotes accurately',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized(seedDemoIfEmpty: false);
      addTearDown(db.close);

      await db.addTransaction(
        type: 'expense',
        amountCents: 3850,
        categoryId: 'c_drink',
        occurredAt: DateTime(2026, 12, 29, 14, 30),
        note: '咖啡, "双份"',
      );

      final csvOut = await DataBackupService.exportTransactionsCsv(db);
      expect(csvOut.startsWith('\uFEFF日期,类型,金额(元)'), isTrue);
      expect(csvOut.contains('38.50'), isTrue);
      expect(csvOut.contains('"咖啡, ""双份"""'), isTrue);
    });
  });

  group('SyncEngine multi-device conflict & bootstrap tests', () {
    test('anonymous bootstrap merge and 2-device LWW tombstone convergence',
        () async {
      final server = InMemorySyncServer();
      final dbA = AppDatabase(NativeDatabase.memory());
      final dbB = AppDatabase(NativeDatabase.memory());
      await dbA.ensureInitialized(seedDemoIfEmpty: false);
      await dbB.ensureInitialized(seedDemoIfEmpty: false);
      addTearDown(() async {
        await dbA.close();
        await dbB.close();
      });

      final syncA = SyncEngine(db: dbA, transport: InMemorySyncTransport(server));
      final syncB = SyncEngine(db: dbB, transport: InMemorySyncTransport(server));

      // Device A creates anonymous local transaction & wish before signing in
      final txId = await dbA.addTransaction(
        type: 'expense',
        amountCents: 19900,
        categoryId: 'c_shop',
        occurredAt: DateTime(2026, 12, 28, 18, 0),
        note: '外套',
      );
      await dbA.addWishlistItem(title: '降噪耳机', priceCents: 129900, isPrimary: true);

      // First sync on Device A pushes anonymous bootstrap data
      final a1 = await syncA.syncNow();
      expect(a1.pushedCount, 2);

      // Device B pulls bootstrap snapshot cleanly
      final b1 = await syncB.syncNow();
      expect(b1.pulledCount, 2);
      expect((await dbB.getActiveTransactions()).length, 1);

      // Offline conflict: Device A updates status at t=old, Device B deletes at t=newer
      final olderTs = DateTime.now().millisecondsSinceEpoch + 1000;
      final newerTs = olderTs + 5000;

      await (dbA.update(dbA.transactions)..where((t) => t.id.equals(txId)))
          .write(TransactionsCompanion(
        valueStatus: const Value('avoidable'),
        updatedAt: Value(olderTs),
      ));
      await dbA.into(dbA.syncOutbox).insert(SyncOutboxCompanion.insert(
        entityType: 'transactions',
        entityId: txId,
        operation: 'upsert',
        clientUpdatedAt: olderTs,
      ));

      await (dbB.update(dbB.transactions)..where((t) => t.id.equals(txId)))
          .write(TransactionsCompanion(
        deletedAt: Value(newerTs),
        updatedAt: Value(newerTs),
      ));
      await dbB.into(dbB.syncOutbox).insert(SyncOutboxCompanion.insert(
        entityType: 'transactions',
        entityId: txId,
        operation: 'delete',
        clientUpdatedAt: newerTs,
      ));

      // Device B pushes newer tombstone first, then Device A syncs
      await syncB.syncNow();
      await syncA.syncNow();

      // Both devices must converge on tombstone (no resurrection!)
      expect(await dbA.getActiveTransactions(), isEmpty);
      expect(await dbB.getActiveTransactions(), isEmpty);
    });

    test('deduplicates cross-device auto-generated recurring billing periods',
        () async {
      final server = InMemorySyncServer();
      final dbA = AppDatabase(NativeDatabase.memory());
      final dbB = AppDatabase(NativeDatabase.memory());
      await dbA.ensureInitialized(seedDemoIfEmpty: false);
      await dbB.ensureInitialized(seedDemoIfEmpty: false);
      addTearDown(() async {
        await dbA.close();
        await dbB.close();
      });

      final syncA = SyncEngine(db: dbA, transport: InMemorySyncTransport(server));
      final syncB = SyncEngine(db: dbB, transport: InMemorySyncTransport(server));

      // Create shared monthly rent rule on A and sync to B
      final start = DateTime(2026, 12, 1, 9, 0).millisecondsSinceEpoch;
      await dbA.into(dbA.recurringRules).insert(RecurringRulesCompanion.insert(
        id: 'r_shared_rent',
        title: '房租',
        amountCents: 220000,
        categoryId: 'c_housing',
        billingDay: 1,
        startedAt: start,
        updatedAt: start,
      ));
      await syncA.syncNow();
      await syncB.syncNow();

      // Both devices offline-generate Dec 2026 rent independently with different UUIDs
      await dbA.syncDueRecurringTransactions(now: DateTime(2026, 12, 10));
      await dbB.syncDueRecurringTransactions(now: DateTime(2026, 12, 10));

      await syncA.syncNow();
      await syncB.syncNow();

      // Device B must have ONLY 1 active Dec 2026 rent transaction, never 2!
      final activeB = await dbB.getActiveTransactions();
      expect(activeB.length, 1);
      expect(activeB.first.amountCents, 220000);
    });
  });
}
