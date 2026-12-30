import 'dart:convert';
import 'package:drift/drift.dart';
import '../../core/database/app_database.dart';
import '../../core/utils/category_icons.dart';

class BackupRestoreResult {
  const BackupRestoreResult({
    required this.transactionsMerged,
    required this.recurringMerged,
    required this.wishesMerged,
  });

  final int transactionsMerged;
  final int recurringMerged;
  final int wishesMerged;
}

/// Data sovereignty service: full JSON backup/restore (LWW) and UTF-8 BOM CSV export.
class DataBackupService {
  const DataBackupService._();

  static const int backupFormatVersion = 2;

  static Future<String> exportFullJson(AppDatabase db) async {
    final prefs = await db.getPreferences();
    final cats = await db.select(db.categories).get();
    final rules = await db.select(db.recurringRules).get();
    final wishes = await db.select(db.wishlistItems).get();
    final txs = await db.select(db.transactions).get();

    final payload = <String, dynamic>{
      'format_version': backupFormatVersion,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'preferences': prefs != null
          ? {
              'default_monthly_budget_cents': prefs.defaultMonthlyBudgetCents,
              'haptics_enabled': prefs.hapticsEnabled,
              'launch_to_entry': prefs.launchToEntry,
              'theme_mode': prefs.themeMode,
              'currency_symbol': prefs.currencySymbol,
              'onboarding_completed': prefs.onboardingCompleted,
              'updated_at': prefs.updatedAt,
            }
          : null,
      'categories': cats
          .map((c) => {
                'id': c.id,
                'name': c.name,
                'type': c.type,
                'icon_key': c.iconKey,
                'sort_order': c.sortOrder,
                'is_system': c.isSystem,
                'updated_at': c.updatedAt,
                'deleted_at': c.deletedAt,
              })
          .toList(),
      'recurring_rules': rules.map(recurringRuleToJson).toList(),
      'wishlist_items': wishes.map(wishlistItemToJson).toList(),
      'transactions': txs.map(transactionToJson).toList(),
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static Future<BackupRestoreResult> restoreFromJson(
    AppDatabase db,
    String rawJson,
  ) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('备份文件格式无效');
    }

    var txMerged = 0;
    var recMerged = 0;
    var wishMerged = 0;

    await db.transaction(() async {
      final prefsJson = decoded['preferences'];
      if (prefsJson is Map<String, dynamic>) {
        final local = await db.getPreferences();
        final remoteUpdated = (prefsJson['updated_at'] as num?)?.toInt() ?? 0;
        if (local == null || remoteUpdated >= local.updatedAt) {
          await db.updatePreferences(
            defaultMonthlyBudgetCents:
                (prefsJson['default_monthly_budget_cents'] as num?)?.toInt(),
            hapticsEnabled: prefsJson['haptics_enabled'] as bool?,
            launchToEntry: prefsJson['launch_to_entry'] as bool?,
            themeMode: prefsJson['theme_mode'] as String?,
            onboardingCompleted: prefsJson['onboarding_completed'] as bool?,
          );
        }
      }

      final catsJson = decoded['categories'];
      if (catsJson is List) {
        for (final item in catsJson) {
          if (item is Map<String, dynamic>) {
            await upsertCategoryLww(db, item);
          }
        }
      }

      final rulesJson = decoded['recurring_rules'];
      if (rulesJson is List) {
        for (final item in rulesJson) {
          if (item is Map<String, dynamic>) {
            if (await upsertRecurringRuleLww(db, item)) recMerged++;
          }
        }
      }

      final wishesJson = decoded['wishlist_items'];
      if (wishesJson is List) {
        for (final item in wishesJson) {
          if (item is Map<String, dynamic>) {
            if (await upsertWishlistItemLww(db, item)) wishMerged++;
          }
        }
      }

      final txsJson = decoded['transactions'];
      if (txsJson is List) {
        for (final item in txsJson) {
          if (item is Map<String, dynamic>) {
            if (await upsertTransactionLww(db, item)) txMerged++;
          }
        }
      }
    });

    return BackupRestoreResult(
      transactionsMerged: txMerged,
      recurringMerged: recMerged,
      wishesMerged: wishMerged,
    );
  }

  /// Exports active transactions as UTF-8 BOM CSV for seamless Excel compatibility.
  static Future<String> exportTransactionsCsv(AppDatabase db) async {
    final cats = await db.select(db.categories).get();
    final catMap = {for (final c in cats) c.id: c.name};
    final reasonMap = {for (final r in kRegretReasons) r.key: r.label};
    final txs = await db.getActiveTransactions();

    final sb = StringBuffer('\uFEFF日期,类型,金额(元),分类,标记,原因,备注,来源\n');
    for (final tx in txs) {
      final dt = DateTime.fromMillisecondsSinceEpoch(tx.occurredAt);
      final dateStr =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
          '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      final typeStr = tx.type == 'income' ? '收入' : '支出';
      final amountStr = (tx.amountCents / 100).toStringAsFixed(2);
      final catStr = catMap[tx.categoryId] ?? tx.categoryId;
      final statusStr = switch (tx.valueStatus) {
        'avoidable' => '不值',
        'worthwhile' => '值得',
        'refunded' => '已退款',
        _ => '',
      };
      final reasonStr =
          tx.regretReason != null ? (reasonMap[tx.regretReason] ?? '') : '';

      sb.writeln([
        _csvCell(dateStr),
        _csvCell(typeStr),
        _csvCell(amountStr),
        _csvCell(catStr),
        _csvCell(statusStr),
        _csvCell(reasonStr),
        _csvCell(tx.note),
        _csvCell(tx.source),
      ].join(','));
    }

    return sb.toString();
  }

  static String _csvCell(String raw) {
    if (raw.contains(',') || raw.contains('"') || raw.contains('\n')) {
      return '"${raw.replaceAll('"', '""')}"';
    }
    return raw;
  }

  // ---------------------------------------------------------------------------
  // SHARED ENTITY SERIALIZERS & LWW MERGE HELPERS (used by Backup + SyncEngine)
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> transactionToJson(TransactionRow t) => {
        'id': t.id,
        'type': t.type,
        'amount_cents': t.amountCents,
        'category_id': t.categoryId,
        'occurred_at': t.occurredAt,
        'note': t.note,
        'value_status': t.valueStatus,
        'regret_reason': t.regretReason,
        'refunded_at': t.refundedAt,
        'wishlist_item_id': t.wishlistItemId,
        'recurring_rule_id': t.recurringRuleId,
        'billing_period': t.billingPeriod,
        'source': t.source,
        'external_fingerprint': t.externalFingerprint,
        'import_batch_id': t.importBatchId,
        'created_at': t.createdAt,
        'updated_at': t.updatedAt,
        'deleted_at': t.deletedAt,
      };

  static Map<String, dynamic> recurringRuleToJson(RecurringRuleRow r) => {
        'id': r.id,
        'title': r.title,
        'amount_cents': r.amountCents,
        'category_id': r.categoryId,
        'cycle': r.cycle,
        'billing_day': r.billingDay,
        'billing_month': r.billingMonth,
        'status': r.status,
        'started_at': r.startedAt,
        'updated_at': r.updatedAt,
        'deleted_at': r.deletedAt,
      };

  static Map<String, dynamic> wishlistItemToJson(WishlistItemRow w) => {
        'id': w.id,
        'title': w.title,
        'price_cents': w.priceCents,
        'is_primary': w.isPrimary,
        'status': w.status,
        'sort_order': w.sortOrder,
        'fulfilled_at': w.fulfilledAt,
        'created_at': w.createdAt,
        'updated_at': w.updatedAt,
        'deleted_at': w.deletedAt,
      };

  static Future<bool> upsertCategoryLww(
    AppDatabase db,
    Map<String, dynamic> j,
  ) async {
    final id = j['id'] as String?;
    if (id == null || id.isEmpty) return false;
    final remoteUpdated = (j['updated_at'] as num?)?.toInt() ?? 0;
    final local = await (db.select(db.categories)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (local != null && local.updatedAt >= remoteUpdated) return false;

    await db.into(db.categories).insertOnConflictUpdate(
          CategoriesCompanion(
            id: Value(id),
            name: Value(j['name'] as String? ?? '分类'),
            type: Value(j['type'] as String? ?? 'expense'),
            iconKey: Value(j['icon_key'] as String? ?? 'dot'),
            sortOrder: Value((j['sort_order'] as num?)?.toInt() ?? 0),
            isSystem: Value(j['is_system'] as bool? ?? false),
            updatedAt: Value(remoteUpdated),
            deletedAt: Value((j['deleted_at'] as num?)?.toInt()),
          ),
        );
    return true;
  }

  static Future<bool> upsertRecurringRuleLww(
    AppDatabase db,
    Map<String, dynamic> j,
  ) async {
    final id = j['id'] as String?;
    if (id == null || id.isEmpty) return false;
    final remoteUpdated = (j['updated_at'] as num?)?.toInt() ?? 0;
    final local = await (db.select(db.recurringRules)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (local != null && local.updatedAt >= remoteUpdated) return false;

    await db.into(db.recurringRules).insertOnConflictUpdate(
          RecurringRulesCompanion(
            id: Value(id),
            title: Value(j['title'] as String? ?? '定期支出'),
            amountCents: Value((j['amount_cents'] as num?)?.toInt() ?? 0),
            categoryId: Value(j['category_id'] as String? ?? 'c_other'),
            cycle: Value(j['cycle'] as String? ?? 'monthly'),
            billingDay: Value((j['billing_day'] as num?)?.toInt() ?? 1),
            billingMonth: Value((j['billing_month'] as num?)?.toInt()),
            status: Value(j['status'] as String? ?? 'active'),
            startedAt: Value((j['started_at'] as num?)?.toInt() ?? remoteUpdated),
            updatedAt: Value(remoteUpdated),
            deletedAt: Value((j['deleted_at'] as num?)?.toInt()),
          ),
        );
    return true;
  }

  static Future<bool> upsertWishlistItemLww(
    AppDatabase db,
    Map<String, dynamic> j,
  ) async {
    final id = j['id'] as String?;
    if (id == null || id.isEmpty) return false;
    final remoteUpdated = (j['updated_at'] as num?)?.toInt() ?? 0;
    final local = await (db.select(db.wishlistItems)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (local != null && local.updatedAt >= remoteUpdated) return false;

    await db.into(db.wishlistItems).insertOnConflictUpdate(
          WishlistItemsCompanion(
            id: Value(id),
            title: Value(j['title'] as String? ?? '心愿'),
            priceCents: Value((j['price_cents'] as num?)?.toInt() ?? 0),
            isPrimary: Value(j['is_primary'] as bool? ?? false),
            status: Value(j['status'] as String? ?? 'active'),
            sortOrder: Value((j['sort_order'] as num?)?.toInt() ?? 0),
            fulfilledAt: Value((j['fulfilled_at'] as num?)?.toInt()),
            createdAt: Value((j['created_at'] as num?)?.toInt() ?? remoteUpdated),
            updatedAt: Value(remoteUpdated),
            deletedAt: Value((j['deleted_at'] as num?)?.toInt()),
          ),
        );
    return true;
  }

  static Future<bool> upsertTransactionLww(
    AppDatabase db,
    Map<String, dynamic> j,
  ) async {
    final id = j['id'] as String?;
    if (id == null || id.isEmpty) return false;
    final remoteUpdated = (j['updated_at'] as num?)?.toInt() ?? 0;
    final remoteDeletedAt = (j['deleted_at'] as num?)?.toInt();

    final local = await (db.select(db.transactions)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (local != null && local.updatedAt >= remoteUpdated) return false;

    // Cross-device recurring period dedup: if another device auto-generated a
    // different UUID for the same (recurring_rule_id, billing_period), keep the
    // existing local row (or replace only if remote is strictly newer).
    final ruleId = j['recurring_rule_id'] as String?;
    final period = j['billing_period'] as String?;
    if (local == null &&
        remoteDeletedAt == null &&
        ruleId != null &&
        period != null) {
      final periodCollision = await (db.select(db.transactions)
            ..where((t) =>
                t.deletedAt.isNull() &
                t.recurringRuleId.equals(ruleId) &
                t.billingPeriod.equals(period)))
          .getSingleOrNull();
      if (periodCollision != null) {
        if (periodCollision.updatedAt >= remoteUpdated) {
          return false;
        }
        // Soft-delete older local duplicate before inserting winning remote row
        await (db.update(db.transactions)
              ..where((t) => t.id.equals(periodCollision.id)))
            .write(TransactionsCompanion(
          deletedAt: Value(remoteUpdated),
          updatedAt: Value(remoteUpdated),
        ));
      }
    }

    await db.into(db.transactions).insertOnConflictUpdate(
          TransactionsCompanion(
            id: Value(id),
            type: Value(j['type'] as String? ?? 'expense'),
            amountCents: Value((j['amount_cents'] as num?)?.toInt() ?? 0),
            categoryId: Value(j['category_id'] as String? ?? 'c_other'),
            occurredAt:
                Value((j['occurred_at'] as num?)?.toInt() ?? remoteUpdated),
            note: Value(j['note'] as String? ?? ''),
            valueStatus: Value(j['value_status'] as String? ?? 'normal'),
            regretReason: Value(j['regret_reason'] as String?),
            refundedAt: Value((j['refunded_at'] as num?)?.toInt()),
            wishlistItemId: Value(j['wishlist_item_id'] as String?),
            recurringRuleId: Value(ruleId),
            billingPeriod: Value(period),
            source: Value(j['source'] as String? ?? 'manual'),
            externalFingerprint: Value(j['external_fingerprint'] as String?),
            importBatchId: Value(j['import_batch_id'] as String?),
            createdAt: Value((j['created_at'] as num?)?.toInt() ?? remoteUpdated),
            updatedAt: Value(remoteUpdated),
            deletedAt: Value(remoteDeletedAt),
          ),
        );
    return true;
  }
}
