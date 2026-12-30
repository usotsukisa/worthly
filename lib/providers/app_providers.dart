import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/database/app_database.dart';
import '../core/utils/date_utils.dart';
import '../features/app_update/app_update_service.dart';

/// Single local-first database instance; can be overridden with in-memory DB in tests.
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final categoriesStreamProvider = StreamProvider<List<CategoryRow>>((ref) {
  return ref.watch(databaseProvider).watchCategories();
});

final transactionsStreamProvider = StreamProvider<List<TransactionRow>>((ref) {
  return ref.watch(databaseProvider).watchTransactions();
});

final recurringRulesStreamProvider =
    StreamProvider<List<RecurringRuleRow>>((ref) {
  return ref.watch(databaseProvider).watchRecurringRules();
});

final wishlistStreamProvider = StreamProvider<List<WishlistItemRow>>((ref) {
  return ref.watch(databaseProvider).watchWishlistItems();
});

final preferencesStreamProvider = StreamProvider<UserPreferenceRow>((ref) {
  return ref.watch(databaseProvider).watchPreferences();
});

final syncMetadataStreamProvider = StreamProvider<SyncMetadataRow?>((ref) {
  return ref.watch(databaseProvider).watchSyncMetadata();
});

class ActiveMonthNotifier extends Notifier<String> {
  @override
  String build() => monthKeyOf(DateTime.now());

  void shift(int deltaMonths) {
    state = shiftMonthKey(state, deltaMonths);
  }

  void setMonth(String monthKey) {
    state = monthKey;
  }
}

final activeMonthProvider = NotifierProvider<ActiveMonthNotifier, String>(
  ActiveMonthNotifier.new,
);

class ActiveTabNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void select(int index) => state = index;
}

final activeTabProvider = NotifierProvider<ActiveTabNotifier, int>(
  ActiveTabNotifier.new,
);

class AvailableUpdateNotifier extends Notifier<UpdateCheckResult?> {
  @override
  UpdateCheckResult? build() => null;

  void setResult(UpdateCheckResult result) => state = result;

  void clear() => state = null;
}

final availableUpdateProvider =
    NotifierProvider<AvailableUpdateNotifier, UpdateCheckResult?>(
  AvailableUpdateNotifier.new,
);
