import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:uuid/uuid.dart';
import '../utils/date_utils.dart';

part 'app_database.g.dart';

const _uuid = Uuid();

String newUuidV7() => _uuid.v7();

// =============================================================================
// TABLES (Schema v1 matching docs/03-DATA-MODEL.md v2.0)
// =============================================================================

@DataClassName('CategoryRow')
class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get type => text()(); // expense | income
  TextColumn get iconKey => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isSystem => boolean().withDefault(const Constant(true))();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TransactionRow')
class Transactions extends Table {
  TextColumn get id => text()();
  TextColumn get type => text()(); // expense | income
  IntColumn get amountCents => integer()();
  TextColumn get categoryId => text().references(Categories, #id)();
  IntColumn get occurredAt => integer()();
  TextColumn get note => text().withDefault(const Constant(''))();

  /// normal | avoidable | worthwhile | refunded | not_applicable
  TextColumn get valueStatus => text().withDefault(const Constant('normal'))();

  /// nullable: impulse | bundle | convenience | unused
  TextColumn get regretReason => text().nullable()();
  IntColumn get refundedAt => integer().nullable()();
  TextColumn get wishlistItemId => text().nullable()();
  TextColumn get recurringRuleId => text().nullable()();

  /// Idempotency key for recurring transactions: YYYY-MM (monthly) or YYYY (yearly).
  TextColumn get billingPeriod => text().nullable()();

  /// manual | recurring | voice_ai | shortcut | wechat_csv | alipay_csv | wishlist
  TextColumn get source => text().withDefault(const Constant('manual'))();
  TextColumn get externalFingerprint => text().nullable()();
  TextColumn get importBatchId => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('RecurringRuleRow')
class RecurringRules extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  IntColumn get amountCents => integer()();
  TextColumn get categoryId => text().references(Categories, #id)();

  /// monthly | yearly
  TextColumn get cycle => text().withDefault(const Constant('monthly'))();
  IntColumn get billingDay => integer()();
  IntColumn get billingMonth => integer().nullable()();

  /// active | paused
  TextColumn get status => text().withDefault(const Constant('active'))();
  IntColumn get startedAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('WishlistItemRow')
class WishlistItems extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  IntColumn get priceCents => integer()();
  BoolColumn get isPrimary => boolean().withDefault(const Constant(false))();

  /// active | fulfilled | archived
  TextColumn get status => text().withDefault(const Constant('active'))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get fulfilledAt => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('UserPreferenceRow')
class UserPreferences extends Table {
  IntColumn get id => integer()();
  IntColumn get defaultMonthlyBudgetCents =>
      integer().withDefault(const Constant(0))();
  BoolColumn get hapticsEnabled =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get launchToEntry =>
      boolean().withDefault(const Constant(false))();

  /// light | dark | system
  TextColumn get themeMode => text().withDefault(const Constant('light'))();
  TextColumn get currencySymbol => text().withDefault(const Constant('¥'))();
  BoolColumn get onboardingCompleted =>
      boolean().withDefault(const Constant(false))();
  TextColumn get ignoredUpdateVersion =>
      text().withDefault(const Constant(''))();
  IntColumn get lastUpdateCheckAt => integer().nullable()();
  TextColumn get updateFeedUrl => text().withDefault(const Constant(''))();
  BoolColumn get autoRecordEnabled =>
      boolean().withDefault(const Constant(false))();

  /// auto | confirm
  TextColumn get autoRecordMode =>
      text().withDefault(const Constant('auto'))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ImportBatchRow')
class ImportBatches extends Table {
  TextColumn get id => text()();
  TextColumn get source => text()(); // wechat_csv | alipay_csv
  TextColumn get fileName => text()();
  IntColumn get importedCount => integer()();
  IntColumn get skippedDuplicateCount => integer()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SyncOutboxRow')
class SyncOutbox extends Table {
  IntColumn get seqId => integer().autoIncrement()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()(); // upsert | delete
  IntColumn get clientUpdatedAt => integer()();
}

@DataClassName('SyncMetadataRow')
class SyncMetadata extends Table {
  IntColumn get id => integer()();
  BoolColumn get enabled => boolean().withDefault(const Constant(false))();
  TextColumn get accountLabel => text().withDefault(const Constant(''))();
  TextColumn get endpointUrl => text().withDefault(const Constant(''))();
  IntColumn get serverCursor => integer().withDefault(const Constant(0))();
  IntColumn get lastSyncedAt => integer().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

// =============================================================================
// DATABASE IMPLEMENTATION
// =============================================================================

@DriftDatabase(tables: [
  Categories,
  Transactions,
  RecurringRules,
  WishlistItems,
  UserPreferences,
  ImportBatches,
  SyncOutbox,
  SyncMetadata,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'worthly_local_db'));

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _createIndexes();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.addColumn(transactions, transactions.importBatchId);
            await m.createTable(importBatches);
            await _createIndexes();
          }
          if (from < 3) {
            await m.createTable(syncMetadata);
          }
          if (from < 4) {
            await m.addColumn(
                userPreferences, userPreferences.ignoredUpdateVersion);
            await m.addColumn(
                userPreferences, userPreferences.lastUpdateCheckAt);
            await m.addColumn(userPreferences, userPreferences.updateFeedUrl);
          }
          if (from < 5) {
            await m.addColumn(
                userPreferences, userPreferences.autoRecordEnabled);
            await m.addColumn(userPreferences, userPreferences.autoRecordMode);
          }
        },
      );

  Future<void> _createIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_tx_occurred_at '
      'ON transactions (deleted_at, occurred_at DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_tx_status_month '
      'ON transactions (deleted_at, value_status, occurred_at DESC)',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_tx_recurring_period '
      'ON transactions (recurring_rule_id, billing_period) '
      'WHERE recurring_rule_id IS NOT NULL AND deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_tx_fingerprint '
      'ON transactions (external_fingerprint) '
      'WHERE external_fingerprint IS NOT NULL AND deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_tx_wishlist '
      'ON transactions (wishlist_item_id) '
      'WHERE wishlist_item_id IS NOT NULL',
    );
  }

  // ---------------------------------------------------------------------------
  // BOOTSTRAP & SEED DATA
  // ---------------------------------------------------------------------------

  static const String sampleSeedTransactionId = 'tx_seed_halo';

  Future<void> ensureInitialized({bool seedDemoIfEmpty = false}) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final existingPrefs =
        await (select(userPreferences)..where((t) => t.id.equals(1)))
            .getSingleOrNull();
    if (existingPrefs == null) {
      await into(userPreferences).insert(
        UserPreferencesCompanion.insert(
          id: const Value(1),
          updatedAt: nowMs,
        ),
      );
    }

    final existingSync = await getSyncMetadata();
    if (existingSync == null) {
      await into(syncMetadata).insert(
        SyncMetadataCompanion.insert(
          id: const Value(1),
          updatedAt: nowMs,
        ),
      );
    }

    final existingCats = await select(categories).get();
    if (existingCats.isEmpty) {
      await _insertBuiltInCategories(nowMs);
    }

    if (seedDemoIfEmpty) {
      final existingTx = await select(transactions).get();
      if (existingTx.isEmpty) {
        await seedSampleDataset();
      }
    }

    await syncDueRecurringTransactions();
  }

  Future<void> _insertBuiltInCategories(int nowMs) async {
    const builtIn = [
      ('c_food', '三餐日食', 'expense', 'utensils', 1),
      ('c_drink', '饮品零食', 'expense', 'cup', 2),
      ('c_transit', '交通通勤', 'expense', 'train', 3),
      ('c_shop', '网购好物', 'expense', 'bag', 4),
      ('c_dining', '社交聚餐', 'expense', 'spark', 5),
      ('c_daily', '日用居家', 'expense', 'home', 6),
      ('c_tech', '数码影音', 'expense', 'chip', 7),
      ('c_fun', '休闲娱乐', 'expense', 'ticket', 8),
      ('c_housing', '住房水电', 'expense', 'building', 9),
      ('c_health', '医疗健康', 'expense', 'heart', 10),
      ('c_comm', '通讯订阅', 'expense', 'wifi', 11),
      ('c_other', '其他消费', 'expense', 'dot', 12),
      ('i_salary', '工资', 'income', 'wallet', 101),
      ('i_side', '兼职', 'income', 'spark', 102),
      ('i_bonus', '奖金', 'income', 'star', 103),
      ('i_other', '其他', 'income', 'dot', 104),
    ];

    await batch((b) {
      b.insertAll(
        categories,
        builtIn.map(
          (c) => CategoriesCompanion.insert(
            id: c.$1,
            name: c.$2,
            type: c.$3,
            iconKey: c.$4,
            sortOrder: Value(c.$5),
            updatedAt: nowMs,
          ),
        ),
      );
    });
  }

  Future<void> seedSampleDataset({DateTime? referenceNow}) async {
    final now = referenceNow ?? DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final thisYear = now.year;
    final thisMonth = now.month;
    final prevMonthDate = DateTime(thisYear, thisMonth - 1, 1);
    final thisKey = monthKeyOf(now);
    final prevKey = monthKeyOf(prevMonthDate);

    DateTime daysAgo(int d, [int hour = 14]) {
      final candidate = now.subtract(Duration(days: d));
      if (candidate.month == thisMonth && candidate.year == thisYear) {
        return DateTime(candidate.year, candidate.month, candidate.day, hour);
      }
      return DateTime(thisYear, thisMonth, 1, hour);
    }

    await transaction(() async {
      await delete(transactions).go();
      await delete(recurringRules).go();
      await delete(wishlistItems).go();

      final startTwoMonthsAgo =
          DateTime(prevMonthDate.year, prevMonthDate.month, 1)
              .millisecondsSinceEpoch;

      // 4 Realistic Recurring Rules (monthly & yearly)
      await batch((b) {
        b.insertAll(recurringRules, [
          RecurringRulesCompanion.insert(
            id: 'r_rent',
            title: '房租',
            amountCents: 220000,
            categoryId: 'c_housing',
            cycle: const Value('monthly'),
            billingDay: 1,
            status: const Value('active'),
            startedAt: startTwoMonthsAgo,
            updatedAt: nowMs,
          ),
          RecurringRulesCompanion.insert(
            id: 'r_media',
            title: '影音会员',
            amountCents: 3800,
            categoryId: 'c_comm',
            cycle: const Value('monthly'),
            billingDay: 15,
            status: const Value('active'),
            startedAt: startTwoMonthsAgo,
            updatedAt: nowMs,
          ),
          RecurringRulesCompanion.insert(
            id: 'r_cloud',
            title: '云盘与工具',
            amountCents: 6800,
            categoryId: 'c_comm',
            cycle: const Value('monthly'),
            billingDay: 20,
            status: const Value('active'),
            startedAt: startTwoMonthsAgo,
            updatedAt: nowMs,
          ),
          RecurringRulesCompanion.insert(
            id: 'r_annual',
            title: '年度购物会员',
            amountCents: 19800,
            categoryId: 'c_comm',
            cycle: const Value('yearly'),
            billingDay: 18,
            billingMonth: Value(thisMonth == 6 ? 11 : 6),
            status: const Value('active'),
            startedAt: startTwoMonthsAgo,
            updatedAt: nowMs,
          ),
        ]);
      });

      // Wishlist items
      const haloTxId = sampleSeedTransactionId;
      await batch((b) {
        b.insertAll(wishlistItems, [
          WishlistItemsCompanion.insert(
            id: 'w_keyboard',
            title: 'Keychron 机械键盘',
            priceCents: 69900,
            isPrimary: const Value(true),
            status: const Value('active'),
            sortOrder: const Value(1),
            createdAt: nowMs - 28 * 86400000,
            updatedAt: nowMs,
          ),
          WishlistItemsCompanion.insert(
            id: 'w_airpods',
            title: 'AirPods Pro 2',
            priceCents: 129900,
            isPrimary: const Value(false),
            status: const Value('active'),
            sortOrder: const Value(2),
            createdAt: nowMs - 40 * 86400000,
            updatedAt: nowMs,
          ),
          WishlistItemsCompanion.insert(
            id: 'w_trip',
            title: '冲绳 4 日自由行',
            priceCents: 520000,
            isPrimary: const Value(false),
            status: const Value('active'),
            sortOrder: const Value(3),
            createdAt: nowMs - 55 * 86400000,
            updatedAt: nowMs,
          ),
          WishlistItemsCompanion.insert(
            id: 'w_halo',
            title: '屏幕挂灯 Halo',
            priceCents: 39900,
            isPrimary: const Value(false),
            status: const Value('fulfilled'),
            sortOrder: const Value(4),
            fulfilledAt: Value(daysAgo(6).millisecondsSinceEpoch),
            createdAt: nowMs - 32 * 86400000,
            updatedAt: nowMs,
          ),
        ]);
      });

      // Current month + previous month realistic transactions
      final seedTxs = <TransactionsCompanion>[
        // Current month
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'income',
          amountCents: 1250000,
          categoryId: 'i_salary',
          occurredAt:
              DateTime(thisYear, thisMonth, 1, 10, 0).millisecondsSinceEpoch,
          note: const Value('本月工资'),
          valueStatus: const Value('not_applicable'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 2800,
          categoryId: 'c_food',
          occurredAt: daysAgo(0, 12).millisecondsSinceEpoch,
          note: const Value('午饭牛肉面'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 1900,
          categoryId: 'c_drink',
          occurredAt: daysAgo(0, 10).millisecondsSinceEpoch,
          note: const Value('拿铁'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 44900,
          categoryId: 'c_tech',
          occurredAt: daysAgo(1, 20).millisecondsSinceEpoch,
          note: const Value('机械键盘键帽套装'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 2600,
          categoryId: 'c_drink',
          occurredAt: daysAgo(1, 15).millisecondsSinceEpoch,
          note: const Value('奶茶加料'),
          valueStatus: const Value('avoidable'),
          regretReason: const Value('impulse'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 32800,
          categoryId: 'c_dining',
          occurredAt: daysAgo(2, 19).millisecondsSinceEpoch,
          note: const Value('周末海鲜自助'),
          valueStatus: const Value('avoidable'),
          regretReason: const Value('impulse'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 19800,
          categoryId: 'c_shop',
          occurredAt: daysAgo(3, 22).millisecondsSinceEpoch,
          note: const Value('直播间凑单收纳盒'),
          valueStatus: const Value('avoidable'),
          regretReason: const Value('bundle'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 3400,
          categoryId: 'c_drink',
          occurredAt: daysAgo(4, 16).millisecondsSinceEpoch,
          note: const Value('便利店零食'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 28900,
          categoryId: 'c_shop',
          occurredAt: daysAgo(5, 18).millisecondsSinceEpoch,
          note: const Value('羊毛围巾'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: haloTxId,
          type: 'expense',
          amountCents: 39900,
          categoryId: 'c_tech',
          occurredAt: daysAgo(6, 14).millisecondsSinceEpoch,
          note: const Value('屏幕挂灯 Halo'),
          valueStatus: const Value('worthwhile'),
          wishlistItemId: const Value('w_halo'),
          source: const Value('wishlist'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 17200,
          categoryId: 'c_shop',
          occurredAt: daysAgo(7, 21).millisecondsSinceEpoch,
          note: const Value('凑满减卫衣'),
          valueStatus: const Value('avoidable'),
          regretReason: const Value('unused'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 2400,
          categoryId: 'c_drink',
          occurredAt: daysAgo(8, 15).millisecondsSinceEpoch,
          note: const Value('果茶'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 5600,
          categoryId: 'c_shop',
          occurredAt: daysAgo(9, 13).millisecondsSinceEpoch,
          note: const Value('手机壳'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 220000,
          categoryId: 'c_housing',
          occurredAt:
              DateTime(thisYear, thisMonth, 1, 9, 0).millisecondsSinceEpoch,
          note: const Value('房租'),
          recurringRuleId: const Value('r_rent'),
          billingPeriod: Value(thisKey),
          source: const Value('recurring'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),

        // Previous month (for Month Switch + MoM comparison)
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'income',
          amountCents: 1250000,
          categoryId: 'i_salary',
          occurredAt: DateTime(prevMonthDate.year, prevMonthDate.month, 10, 10)
              .millisecondsSinceEpoch,
          note: const Value('上月工资'),
          valueStatus: const Value('not_applicable'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 62000,
          categoryId: 'c_shop',
          occurredAt: DateTime(prevMonthDate.year, prevMonthDate.month, 22, 20)
              .millisecondsSinceEpoch,
          note: const Value('促销囤货服饰'),
          valueStatus: const Value('avoidable'),
          regretReason: const Value('bundle'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 46000,
          categoryId: 'c_dining',
          occurredAt: DateTime(prevMonthDate.year, prevMonthDate.month, 16, 19)
              .millisecondsSinceEpoch,
          note: const Value('临时聚餐'),
          valueStatus: const Value('avoidable'),
          regretReason: const Value('impulse'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 16000,
          categoryId: 'c_drink',
          occurredAt: DateTime(prevMonthDate.year, prevMonthDate.month, 12, 15)
              .millisecondsSinceEpoch,
          note: const Value('多杯饮品甜品'),
          valueStatus: const Value('avoidable'),
          regretReason: const Value('convenience'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
        TransactionsCompanion.insert(
          id: newUuidV7(),
          type: 'expense',
          amountCents: 220000,
          categoryId: 'c_housing',
          occurredAt: DateTime(prevMonthDate.year, prevMonthDate.month, 1, 9)
              .millisecondsSinceEpoch,
          note: const Value('房租'),
          recurringRuleId: const Value('r_rent'),
          billingPeriod: Value(prevKey),
          source: const Value('recurring'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
      ];

      await batch((b) => b.insertAll(transactions, seedTxs));
    });
  }

  // ---------------------------------------------------------------------------
  // REACTIVE STREAMS
  // ---------------------------------------------------------------------------

  Stream<List<CategoryRow>> watchCategories() => (select(categories)
        ..where((t) => t.deletedAt.isNull())
        ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
      .watch();

  Stream<List<TransactionRow>> watchTransactions() => (select(transactions)
        ..where((t) => t.deletedAt.isNull())
        ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]))
      .watch();

  Stream<List<RecurringRuleRow>> watchRecurringRules() => (select(recurringRules)
        ..where((t) => t.deletedAt.isNull())
        ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
      .watch();

  Stream<List<WishlistItemRow>> watchWishlistItems() => (select(wishlistItems)
        ..where((t) => t.deletedAt.isNull())
        ..orderBy([
          (t) => OrderingTerm.desc(t.isPrimary),
          (t) => OrderingTerm.asc(t.sortOrder),
          (t) => OrderingTerm.desc(t.createdAt),
        ]))
      .watch();

  Stream<UserPreferenceRow> watchPreferences() =>
      (select(userPreferences)..where((t) => t.id.equals(1)))
          .watchSingle();

  Future<UserPreferenceRow?> getPreferences() =>
      (select(userPreferences)..where((t) => t.id.equals(1)))
          .getSingleOrNull();

  // ---------------------------------------------------------------------------
  // TRANSACTIONS & RECURRING ENGINE (IDEMPOTENT)
  // ---------------------------------------------------------------------------

  Future<String> addTransaction({
    required String type,
    required int amountCents,
    required String categoryId,
    required DateTime occurredAt,
    String note = '',
    String source = 'manual',
    String cycle = 'once', // once | monthly | yearly
    String? externalFingerprint,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final txId = newUuidV7();

    await transaction(() async {
      String? ruleId;
      String? period;

      if (type == 'expense' && (cycle == 'monthly' || cycle == 'yearly')) {
        ruleId = newUuidV7();
        period = cycle == 'yearly'
            ? '${occurredAt.year}'
            : monthKeyOf(occurredAt);
        await into(recurringRules).insert(
          RecurringRulesCompanion.insert(
            id: ruleId,
            title: note.isNotEmpty ? note : categoryId,
            amountCents: amountCents,
            categoryId: categoryId,
            cycle: Value(cycle),
            billingDay: occurredAt.day,
            billingMonth: Value(cycle == 'yearly' ? occurredAt.month : null),
            status: const Value('active'),
            startedAt: occurredAt.millisecondsSinceEpoch,
            updatedAt: nowMs,
          ),
        );
        await _recordOutbox('recurring_rules', ruleId, 'upsert', nowMs);
      }

      await into(transactions).insert(
        TransactionsCompanion.insert(
          id: txId,
          type: type,
          amountCents: amountCents,
          categoryId: categoryId,
          occurredAt: occurredAt.millisecondsSinceEpoch,
          note: Value(note),
          valueStatus: Value(type == 'income' ? 'not_applicable' : 'normal'),
          recurringRuleId: Value(ruleId),
          billingPeriod: Value(period),
          source: Value(source),
          externalFingerprint: Value(externalFingerprint),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
      );
      await _recordOutbox('transactions', txId, 'upsert', nowMs);
    });

    return txId;
  }

  /// Idempotently writes a payment captured from an Android notification.
  /// Deduplicates by exact [externalFingerprint] AND by a 2-minute cross-channel
  /// echo window (e.g. WeChat Pay notification + bank card SMS for the same charge).
  Future<({String? txId, bool skippedDuplicate})> addAutoRecordedTransaction({
    required String type,
    required int amountCents,
    required String categoryId,
    required DateTime occurredAt,
    required String note,
    required String externalFingerprint,
  }) async {
    final existingByFp = await (select(transactions)
          ..where((t) =>
              t.deletedAt.isNull() &
              t.externalFingerprint.equals(externalFingerprint)))
        .get();
    if (existingByFp.isNotEmpty) {
      return (txId: null, skippedDuplicate: true);
    }

    // Cross-channel echo dedup within ±120 seconds for auto-captured payments
    final occurredMs = occurredAt.millisecondsSinceEpoch;
    final windowStart = occurredMs - 120000;
    final windowEnd = occurredMs + 120000;
    final nearby = await (select(transactions)
          ..where((t) =>
              t.deletedAt.isNull() &
              t.source.equals('auto_notification') &
              t.type.equals(type) &
              t.amountCents.equals(amountCents) &
              t.occurredAt.isBiggerOrEqualValue(windowStart) &
              t.occurredAt.isSmallerOrEqualValue(windowEnd)))
        .get();
    if (nearby.isNotEmpty) {
      return (txId: null, skippedDuplicate: true);
    }

    final id = await addTransaction(
      type: type,
      amountCents: amountCents,
      categoryId: categoryId,
      occurredAt: occurredAt,
      note: note,
      source: 'auto_notification',
      externalFingerprint: externalFingerprint,
    );
    return (txId: id, skippedDuplicate: false);
  }

  /// Idempotently generates due recurring transactions up to [now].
  /// Enforces unique `(recurring_rule_id, billing_period)` and month-end day clamping.
  Future<int> syncDueRecurringTransactions({DateTime? now}) async {
    final ref = now ?? DateTime.now();
    final todayEnd = DateTime(ref.year, ref.month, ref.day, 23, 59, 59);
    final rules = await (select(recurringRules)
          ..where((t) => t.deletedAt.isNull() & t.status.equals('active')))
        .get();

    var createdCount = 0;
    final nowMs = ref.millisecondsSinceEpoch;

    for (final rule in rules) {
      final start = DateTime.fromMillisecondsSinceEpoch(rule.startedAt);
      final dueEntries = <(String period, DateTime dueDate)>[];

      if (rule.cycle == 'yearly') {
        final targetMonth = (rule.billingMonth ?? start.month).clamp(1, 12);
        for (var y = start.year; y <= ref.year; y++) {
          final due = clampBillingDate(y, targetMonth, rule.billingDay);
          if (!due.isBefore(DateTime(start.year, start.month, start.day)) &&
              !due.isAfter(todayEnd)) {
            dueEntries.add(('$y', due));
          }
        }
      } else {
        var cursor = DateTime(start.year, start.month, 1);
        final endMonth = DateTime(ref.year, ref.month, 1);
        while (!cursor.isAfter(endMonth)) {
          final due =
              clampBillingDate(cursor.year, cursor.month, rule.billingDay);
          if (!due.isBefore(DateTime(start.year, start.month, start.day)) &&
              !due.isAfter(todayEnd)) {
            dueEntries.add((monthKeyOf(cursor), due));
          }
          cursor = DateTime(cursor.year, cursor.month + 1, 1);
        }
      }

      for (final (period, dueDate) in dueEntries) {
        final existing = await (select(transactions)
              ..where((t) =>
                  t.deletedAt.isNull() &
                  t.recurringRuleId.equals(rule.id) &
                  t.billingPeriod.equals(period)))
            .getSingleOrNull();
        if (existing != null) continue;

        final txId = newUuidV7();
        await into(transactions).insert(
          TransactionsCompanion.insert(
            id: txId,
            type: 'expense',
            amountCents: rule.amountCents,
            categoryId: rule.categoryId,
            occurredAt: dueDate.millisecondsSinceEpoch,
            note: Value(rule.title),
            valueStatus: const Value('normal'),
            recurringRuleId: Value(rule.id),
            billingPeriod: Value(period),
            source: const Value('recurring'),
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
        await _recordOutbox('transactions', txId, 'upsert', nowMs);
        createdCount++;
      }
    }

    return createdCount;
  }

  Future<void> setTransactionValueStatus(
    String txId,
    String valueStatus, {
    String? regretReason,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await (update(transactions)..where((t) => t.id.equals(txId))).write(
      TransactionsCompanion(
        valueStatus: Value(valueStatus),
        regretReason: Value(valueStatus == 'avoidable' ? regretReason : null),
        refundedAt: Value(valueStatus == 'refunded' ? nowMs : null),
        updatedAt: Value(nowMs),
      ),
    );
    await _recordOutbox('transactions', txId, 'upsert', nowMs);
  }

  Future<void> setTransactionRegretReason(String txId, String? reason) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await (update(transactions)..where((t) => t.id.equals(txId))).write(
      TransactionsCompanion(
        regretReason: Value(reason),
        updatedAt: Value(nowMs),
      ),
    );
    await _recordOutbox('transactions', txId, 'upsert', nowMs);
  }

  Future<void> updateTransaction({
    required String txId,
    int? amountCents,
    String? categoryId,
    String? note,
    DateTime? occurredAt,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await (update(transactions)..where((t) => t.id.equals(txId))).write(
      TransactionsCompanion(
        amountCents:
            amountCents != null ? Value(amountCents) : const Value.absent(),
        categoryId:
            categoryId != null ? Value(categoryId) : const Value.absent(),
        note: note != null ? Value(note) : const Value.absent(),
        occurredAt: occurredAt != null
            ? Value(occurredAt.millisecondsSinceEpoch)
            : const Value.absent(),
        updatedAt: Value(nowMs),
      ),
    );
    await _recordOutbox('transactions', txId, 'upsert', nowMs);
  }

  Future<void> softDeleteTransaction(String txId) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await (update(transactions)..where((t) => t.id.equals(txId))).write(
      TransactionsCompanion(
        deletedAt: Value(nowMs),
        updatedAt: Value(nowMs),
      ),
    );
    await _recordOutbox('transactions', txId, 'delete', nowMs);
  }

  // ---------------------------------------------------------------------------
  // RECURRING RULES CRUD (Historical Transactions Remain Immutable)
  // ---------------------------------------------------------------------------

  Future<String> createRecurringRule({
    required String title,
    required int amountCents,
    required String categoryId,
    required String cycle,
    required int billingDay,
    int? billingMonth,
  }) async {
    final now = DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final id = newUuidV7();
    await into(recurringRules).insert(
      RecurringRulesCompanion.insert(
        id: id,
        title: title,
        amountCents: amountCents,
        categoryId: categoryId,
        cycle: Value(cycle),
        billingDay: billingDay.clamp(1, 31),
        billingMonth: Value(cycle == 'yearly' ? (billingMonth ?? now.month) : null),
        status: const Value('active'),
        startedAt: nowMs,
        updatedAt: nowMs,
      ),
    );
    await _recordOutbox('recurring_rules', id, 'upsert', nowMs);
    return id;
  }

  Future<void> toggleRecurringStatus(String ruleId, bool active) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await (update(recurringRules)..where((t) => t.id.equals(ruleId))).write(
      RecurringRulesCompanion(
        status: Value(active ? 'active' : 'paused'),
        updatedAt: Value(nowMs),
      ),
    );
    await _recordOutbox('recurring_rules', ruleId, 'upsert', nowMs);
  }

  Future<void> updateRecurringAmount(String ruleId, int newAmountCents) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await (update(recurringRules)..where((t) => t.id.equals(ruleId))).write(
      RecurringRulesCompanion(
        amountCents: Value(newAmountCents),
        updatedAt: Value(nowMs),
      ),
    );
    await _recordOutbox('recurring_rules', ruleId, 'upsert', nowMs);
  }

  Future<void> softDeleteRecurringRule(String ruleId) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await (update(recurringRules)..where((t) => t.id.equals(ruleId))).write(
      RecurringRulesCompanion(
        deletedAt: Value(nowMs),
        updatedAt: Value(nowMs),
      ),
    );
    await _recordOutbox('recurring_rules', ruleId, 'delete', nowMs);
  }

  // ---------------------------------------------------------------------------
  // WISHLIST CRUD & ATOMIC FULFILLMENT
  // ---------------------------------------------------------------------------

  Future<String> addWishlistItem({
    required String title,
    required int priceCents,
    bool isPrimary = false,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final id = newUuidV7();
    await transaction(() async {
      if (isPrimary) {
        await update(wishlistItems)
            .write(const WishlistItemsCompanion(isPrimary: Value(false)));
      }
      await into(wishlistItems).insert(
        WishlistItemsCompanion.insert(
          id: id,
          title: title,
          priceCents: priceCents,
          isPrimary: Value(isPrimary),
          status: const Value('active'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
      );
      await _recordOutbox('wishlist_items', id, 'upsert', nowMs);
    });
    return id;
  }

  Future<void> setPrimaryWish(String wishId) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      await update(wishlistItems)
          .write(const WishlistItemsCompanion(isPrimary: Value(false)));
      await (update(wishlistItems)..where((t) => t.id.equals(wishId))).write(
        WishlistItemsCompanion(
          isPrimary: const Value(true),
          updatedAt: Value(nowMs),
        ),
      );
      await _recordOutbox('wishlist_items', wishId, 'upsert', nowMs);
    });
  }

  Future<void> updateWishlistItem({
    required String wishId,
    required String title,
    required int priceCents,
    bool? isPrimary,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      if (isPrimary == true) {
        await update(wishlistItems)
            .write(const WishlistItemsCompanion(isPrimary: Value(false)));
      }
      await (update(wishlistItems)..where((t) => t.id.equals(wishId))).write(
        WishlistItemsCompanion(
          title: Value(title),
          priceCents: Value(priceCents),
          isPrimary:
              isPrimary != null ? Value(isPrimary) : const Value.absent(),
          updatedAt: Value(nowMs),
        ),
      );
      await _recordOutbox('wishlist_items', wishId, 'upsert', nowMs);
    });
  }

  Future<void> softDeleteWishlistItem(String wishId) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await (update(wishlistItems)..where((t) => t.id.equals(wishId))).write(
      WishlistItemsCompanion(
        deletedAt: Value(nowMs),
        isPrimary: const Value(false),
        updatedAt: Value(nowMs),
      ),
    );
    await _recordOutbox('wishlist_items', wishId, 'delete', nowMs);
  }

  Future<String> fulfillWishlistItem({
    required String wishId,
    required int actualPaidCents,
    String categoryId = 'c_shop',
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final txId = newUuidV7();
    await transaction(() async {
      final wish = await (select(wishlistItems)
            ..where((t) => t.id.equals(wishId)))
          .getSingle();
      await (update(wishlistItems)..where((t) => t.id.equals(wishId))).write(
        WishlistItemsCompanion(
          status: const Value('fulfilled'),
          fulfilledAt: Value(nowMs),
          isPrimary: const Value(false),
          updatedAt: Value(nowMs),
        ),
      );
      await into(transactions).insert(
        TransactionsCompanion.insert(
          id: txId,
          type: 'expense',
          amountCents: actualPaidCents,
          categoryId: categoryId,
          occurredAt: nowMs,
          note: Value(wish.title),
          valueStatus: const Value('normal'),
          wishlistItemId: Value(wishId),
          source: const Value('wishlist'),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
      );
      await _recordOutbox('wishlist_items', wishId, 'upsert', nowMs);
      await _recordOutbox('transactions', txId, 'upsert', nowMs);
    });
    return txId;
  }

  // ---------------------------------------------------------------------------
  // CSV IMPORT BATCHES & DEDUP QUERIES
  // ---------------------------------------------------------------------------

  Future<Set<String>> getExistingFingerprints() async {
    final rows = await (select(transactions)
          ..where((t) =>
              t.deletedAt.isNull() & t.externalFingerprint.isNotNull()))
        .get();
    return rows
        .map((r) => r.externalFingerprint)
        .whereType<String>()
        .toSet();
  }

  Future<List<TransactionRow>> getActiveTransactions() {
    return (select(transactions)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]))
        .get();
  }

  Future<List<RecurringRuleRow>> getActiveRecurringRules() {
    return (select(recurringRules)
          ..where((t) => t.deletedAt.isNull() & t.status.equals('active')))
        .get();
  }

  Future<({String batchId, int importedCount, int createdRecurringCount})>
      commitCsvImportBatch({
    required String source,
    required String fileName,
    required int skippedDuplicateCount,
    required List<
            ({
              String type,
              int amountCents,
              String categoryId,
              DateTime occurredAt,
              String note,
              String externalFingerprint,
            })>
        items,
    List<
            ({
              String title,
              int amountCents,
              String categoryId,
              int billingDay,
            })>
        newRecurringRules = const [],
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final batchId = newUuidV7();
    var createdRecurring = 0;

    await transaction(() async {
      await into(importBatches).insert(
        ImportBatchesCompanion.insert(
          id: batchId,
          source: source,
          fileName: fileName,
          importedCount: items.length,
          skippedDuplicateCount: skippedDuplicateCount,
          createdAt: nowMs,
        ),
      );

      final createdRuleMap = <String, String>{};
      for (final r in newRecurringRules) {
        final ruleId = newUuidV7();
        await into(recurringRules).insert(
          RecurringRulesCompanion.insert(
            id: ruleId,
            title: r.title,
            amountCents: r.amountCents,
            categoryId: r.categoryId,
            cycle: const Value('monthly'),
            billingDay: r.billingDay.clamp(1, 31),
            status: const Value('active'),
            startedAt: nowMs,
            updatedAt: nowMs,
          ),
        );
        await _recordOutbox('recurring_rules', ruleId, 'upsert', nowMs);
        createdRuleMap['${r.title.toLowerCase()}|${r.amountCents}'] = ruleId;
        createdRecurring++;
      }

      for (final item in items) {
        final txId = newUuidV7();
        final matchedRuleId =
            createdRuleMap['${item.note.toLowerCase()}|${item.amountCents}'];
        await into(transactions).insert(
          TransactionsCompanion.insert(
            id: txId,
            type: item.type,
            amountCents: item.amountCents,
            categoryId: item.categoryId,
            occurredAt: item.occurredAt.millisecondsSinceEpoch,
            note: Value(item.note),
            valueStatus:
                Value(item.type == 'income' ? 'not_applicable' : 'normal'),
            recurringRuleId: Value(matchedRuleId),
            billingPeriod: Value(
              matchedRuleId != null ? monthKeyOf(item.occurredAt) : null,
            ),
            source: Value(source),
            externalFingerprint: Value(item.externalFingerprint),
            importBatchId: Value(batchId),
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
        await _recordOutbox('transactions', txId, 'upsert', nowMs);
      }
    });

    return (
      batchId: batchId,
      importedCount: items.length,
      createdRecurringCount: createdRecurring,
    );
  }

  // ---------------------------------------------------------------------------
  // PREFERENCES
  // ---------------------------------------------------------------------------

  Future<void> updatePreferences({
    int? defaultMonthlyBudgetCents,
    bool? hapticsEnabled,
    bool? launchToEntry,
    String? themeMode,
    bool? onboardingCompleted,
    String? ignoredUpdateVersion,
    int? lastUpdateCheckAt,
    String? updateFeedUrl,
    bool? autoRecordEnabled,
    String? autoRecordMode,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await (update(userPreferences)..where((t) => t.id.equals(1))).write(
      UserPreferencesCompanion(
        defaultMonthlyBudgetCents: defaultMonthlyBudgetCents != null
            ? Value(defaultMonthlyBudgetCents)
            : const Value.absent(),
        hapticsEnabled: hapticsEnabled != null
            ? Value(hapticsEnabled)
            : const Value.absent(),
        launchToEntry: launchToEntry != null
            ? Value(launchToEntry)
            : const Value.absent(),
        themeMode:
            themeMode != null ? Value(themeMode) : const Value.absent(),
        onboardingCompleted: onboardingCompleted != null
            ? Value(onboardingCompleted)
            : const Value.absent(),
        ignoredUpdateVersion: ignoredUpdateVersion != null
            ? Value(ignoredUpdateVersion)
            : const Value.absent(),
        lastUpdateCheckAt: lastUpdateCheckAt != null
            ? Value(lastUpdateCheckAt)
            : const Value.absent(),
        updateFeedUrl: updateFeedUrl != null
            ? Value(updateFeedUrl)
            : const Value.absent(),
        autoRecordEnabled: autoRecordEnabled != null
            ? Value(autoRecordEnabled)
            : const Value.absent(),
        autoRecordMode: autoRecordMode != null
            ? Value(autoRecordMode)
            : const Value.absent(),
        updatedAt: Value(nowMs),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SYNC METADATA, OUTBOX & DATA WIPE
  // ---------------------------------------------------------------------------

  Stream<SyncMetadataRow?> watchSyncMetadata() =>
      (select(syncMetadata)..where((t) => t.id.equals(1)))
          .watchSingleOrNull();

  Future<SyncMetadataRow?> getSyncMetadata() =>
      (select(syncMetadata)..where((t) => t.id.equals(1))).getSingleOrNull();

  Future<void> updateSyncMetadata({
    bool? enabled,
    String? accountLabel,
    String? endpointUrl,
    int? serverCursor,
    int? lastSyncedAt,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final existing = await getSyncMetadata();
    if (existing == null) {
      await into(syncMetadata).insert(
        SyncMetadataCompanion.insert(
          id: const Value(1),
          enabled: Value(enabled ?? false),
          accountLabel: Value(accountLabel ?? ''),
          endpointUrl: Value(endpointUrl ?? ''),
          serverCursor: Value(serverCursor ?? 0),
          lastSyncedAt: Value(lastSyncedAt),
          updatedAt: nowMs,
        ),
      );
      return;
    }
    await (update(syncMetadata)..where((t) => t.id.equals(1))).write(
      SyncMetadataCompanion(
        enabled: enabled != null ? Value(enabled) : const Value.absent(),
        accountLabel:
            accountLabel != null ? Value(accountLabel) : const Value.absent(),
        endpointUrl:
            endpointUrl != null ? Value(endpointUrl) : const Value.absent(),
        serverCursor:
            serverCursor != null ? Value(serverCursor) : const Value.absent(),
        lastSyncedAt:
            lastSyncedAt != null ? Value(lastSyncedAt) : const Value.absent(),
        updatedAt: Value(nowMs),
      ),
    );
  }

  Future<List<SyncOutboxRow>> getPendingOutbox({int limit = 200}) {
    return (select(syncOutbox)
          ..orderBy([(t) => OrderingTerm.asc(t.seqId)])
          ..limit(limit))
        .get();
  }

  Future<void> clearOutboxUpTo(int maxSeqId) async {
    await (delete(syncOutbox)..where((t) => t.seqId.isSmallerOrEqualValue(maxSeqId)))
        .go();
  }

  Future<void> clearAllUserData({
    bool resetBudget = false,
    bool resetOnboarding = false,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      await delete(transactions).go();
      await delete(recurringRules).go();
      await delete(wishlistItems).go();
      await delete(importBatches).go();
      await delete(syncOutbox).go();
      await (update(syncMetadata)..where((t) => t.id.equals(1))).write(
        SyncMetadataCompanion(
          serverCursor: const Value(0),
          updatedAt: Value(nowMs),
        ),
      );
      if (resetBudget || resetOnboarding) {
        await (update(userPreferences)..where((t) => t.id.equals(1))).write(
          UserPreferencesCompanion(
            defaultMonthlyBudgetCents:
                resetBudget ? const Value(0) : const Value.absent(),
            onboardingCompleted:
                resetOnboarding ? const Value(false) : const Value.absent(),
            updatedAt: Value(nowMs),
          ),
        );
      }
    });
  }

  Future<void> _recordOutbox(
    String entityType,
    String entityId,
    String operation,
    int clientUpdatedAt,
  ) async {
    await into(syncOutbox).insert(
      SyncOutboxCompanion.insert(
        entityType: entityType,
        entityId: entityId,
        operation: operation,
        clientUpdatedAt: clientUpdatedAt,
      ),
    );
  }
}
