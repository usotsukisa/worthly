import 'dart:convert';
import 'dart:io';
import '../../core/database/app_database.dart';
import '../backup/data_backup_service.dart';

class SyncChange {
  const SyncChange({
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.payload,
    required this.clientUpdatedAt,
    this.serverSeq = 0,
  });

  final String entityType; // recurring_rules | wishlist_items | transactions
  final String entityId;
  final String operation; // upsert | delete
  final Map<String, dynamic> payload;
  final int clientUpdatedAt;
  final int serverSeq;

  Map<String, dynamic> toJson() => {
        'entity_type': entityType,
        'entity_id': entityId,
        'operation': operation,
        'payload': payload,
        'client_updated_at': clientUpdatedAt,
        'server_seq': serverSeq,
      };

  static SyncChange fromJson(Map<String, dynamic> j) => SyncChange(
        entityType: j['entity_type'] as String,
        entityId: j['entity_id'] as String,
        operation: j['operation'] as String? ?? 'upsert',
        payload: Map<String, dynamic>.from(
          (j['payload'] as Map?) ?? const <String, dynamic>{},
        ),
        clientUpdatedAt: (j['client_updated_at'] as num?)?.toInt() ?? 0,
        serverSeq: (j['server_seq'] as num?)?.toInt() ?? 0,
      );
}

class SyncPullResponse {
  const SyncPullResponse({
    required this.changes,
    required this.nextCursor,
    required this.hasMore,
  });

  final List<SyncChange> changes;
  final int nextCursor;
  final bool hasMore;
}

class SyncPushResponse {
  const SyncPushResponse({
    required this.acceptedCount,
    required this.serverCursor,
  });

  final int acceptedCount;
  final int serverCursor;
}

class SyncRunSummary {
  const SyncRunSummary({
    required this.pulledCount,
    required this.pushedCount,
    required this.newCursor,
  });

  final int pulledCount;
  final int pushedCount;
  final int newCursor;
}

abstract interface class SyncTransport {
  Future<SyncPullResponse> pull({required int cursor, int limit = 200});

  Future<SyncPushResponse> push({
    required String clientBatchId,
    required List<SyncChange> changes,
  });
}

/// Production REST transport speaking the 2-endpoint Worthly sync contract:
/// - `GET /v1/sync/pull?cursor={server_seq}&limit=200`
/// - `POST /v1/sync/push`
class HttpSyncTransport implements SyncTransport {
  HttpSyncTransport({
    required this.baseUrl,
    this.authToken,
    HttpClient? httpClient,
  }) : _client = httpClient ?? HttpClient();

  final String baseUrl;
  final String? authToken;
  final HttpClient _client;

  Uri _buildUri(String path, [Map<String, String>? query]) {
    final trimmed =
        baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    return Uri.parse('$trimmed$path').replace(queryParameters: query);
  }

  @override
  Future<SyncPullResponse> pull({required int cursor, int limit = 200}) async {
    final req = await _client
        .getUrl(_buildUri('/v1/sync/pull', {
          'cursor': '$cursor',
          'limit': '$limit',
        }))
        .timeout(const Duration(seconds: 10));
    if (authToken != null && authToken!.isNotEmpty) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $authToken');
    }
    final res = await req.close().timeout(const Duration(seconds: 10));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('Sync pull failed (${res.statusCode}): $body');
    }
    final data = jsonDecode(body) as Map<String, dynamic>;
    final rawChanges = (data['changes'] as List?) ?? const [];
    return SyncPullResponse(
      changes: rawChanges
          .whereType<Map<String, dynamic>>()
          .map(SyncChange.fromJson)
          .toList(),
      nextCursor: (data['next_cursor'] as num?)?.toInt() ?? cursor,
      hasMore: data['has_more'] as bool? ?? false,
    );
  }

  @override
  Future<SyncPushResponse> push({
    required String clientBatchId,
    required List<SyncChange> changes,
  }) async {
    final req = await _client
        .postUrl(_buildUri('/v1/sync/push'))
        .timeout(const Duration(seconds: 10));
    req.headers.contentType = ContentType.json;
    if (authToken != null && authToken!.isNotEmpty) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $authToken');
    }
    req.write(jsonEncode({
      'client_batch_id': clientBatchId,
      'changes': changes.map((c) => c.toJson()).toList(),
    }));
    final res = await req.close().timeout(const Duration(seconds: 10));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('Sync push failed (${res.statusCode}): $body');
    }
    final data = jsonDecode(body) as Map<String, dynamic>;
    return SyncPushResponse(
      acceptedCount: (data['accepted_count'] as num?)?.toInt() ?? changes.length,
      serverCursor: (data['server_cursor'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Deterministic in-memory sync server implementing server-side LWW + monotonic `server_seq`.
/// Used in multi-device conflict integration tests and offline demos.
class InMemorySyncServer {
  int _seq = 0;
  final Map<String, SyncChange> _store = {};
  final Set<String> _processedBatches = {};

  SyncPullResponse pull({required int cursor, int limit = 200}) {
    final matching = _store.values
        .where((c) => c.serverSeq > cursor)
        .toList()
      ..sort((a, b) => a.serverSeq.compareTo(b.serverSeq));
    final slice = matching.take(limit).toList();
    final nextCursor = slice.isEmpty ? cursor : slice.last.serverSeq;
    return SyncPullResponse(
      changes: slice,
      nextCursor: nextCursor,
      hasMore: matching.length > limit,
    );
  }

  SyncPushResponse push({
    required String clientBatchId,
    required List<SyncChange> changes,
  }) {
    if (_processedBatches.contains(clientBatchId)) {
      return SyncPushResponse(acceptedCount: 0, serverCursor: _seq);
    }
    _processedBatches.add(clientBatchId);
    var accepted = 0;
    for (final change in changes) {
      final key = '${change.entityType}|${change.entityId}';
      final existing = _store[key];
      if (existing != null &&
          existing.clientUpdatedAt > change.clientUpdatedAt) {
        continue;
      }
      _seq++;
      _store[key] = SyncChange(
        entityType: change.entityType,
        entityId: change.entityId,
        operation: change.operation,
        payload: Map<String, dynamic>.from(change.payload),
        clientUpdatedAt: change.clientUpdatedAt,
        serverSeq: _seq,
      );
      accepted++;
    }
    return SyncPushResponse(acceptedCount: accepted, serverCursor: _seq);
  }
}

class InMemorySyncTransport implements SyncTransport {
  InMemorySyncTransport(this.server);

  final InMemorySyncServer server;

  @override
  Future<SyncPullResponse> pull({required int cursor, int limit = 200}) async =>
      server.pull(cursor: cursor, limit: limit);

  @override
  Future<SyncPushResponse> push({
    required String clientBatchId,
    required List<SyncChange> changes,
  }) async =>
      server.push(clientBatchId: clientBatchId, changes: changes);
}

/// Local-First incremental sync coordinator:
/// 1. Pulls remote changes since local `serverCursor` and merges via LWW + tombstones.
/// 2. On first login (`cursor == 0`), performs full anonymous Bootstrap Merge upload.
/// 3. Otherwise drains `sync_outbox` idempotently and clears acknowledged entries.
class SyncEngine {
  SyncEngine({
    required this.db,
    required this.transport,
  });

  final AppDatabase db;
  final SyncTransport transport;

  Future<SyncRunSummary> syncNow() async {
    final meta = await db.getSyncMetadata();
    final initialCursor = meta?.serverCursor ?? 0;
    var cursor = initialCursor;
    var totalPulled = 0;

    // 1. Pull loop
    while (true) {
      final pullRes = await transport.pull(cursor: cursor);
      if (pullRes.changes.isNotEmpty) {
        await db.transaction(() async {
          // Apply parent entities before transactions to satisfy FK order
          final ordered = _orderForApply(pullRes.changes);
          for (final ch in ordered) {
            final applied = await _applyRemoteChange(ch);
            if (applied) totalPulled++;
          }
        });
      }
      cursor = pullRes.nextCursor;
      if (!pullRes.hasMore) break;
    }

    // 2. Build outgoing push batch (Bootstrap full snapshot on cursor == 0, else outbox)
    final outboxRows = await db.getPendingOutbox(limit: 500);
    final maxOutboxSeq =
        outboxRows.isEmpty ? 0 : outboxRows.last.seqId;

    final outgoing = initialCursor == 0
        ? await _buildBootstrapChanges()
        : await _buildOutboxChanges(outboxRows);

    var totalPushed = 0;
    if (outgoing.isNotEmpty) {
      final pushRes = await transport.push(
        clientBatchId: newUuidV7(),
        changes: outgoing,
      );
      totalPushed = pushRes.acceptedCount;
      if (pushRes.serverCursor > cursor) {
        cursor = pushRes.serverCursor;
      }
    }

    if (maxOutboxSeq > 0) {
      await db.clearOutboxUpTo(maxOutboxSeq);
    }

    await db.updateSyncMetadata(
      serverCursor: cursor,
      lastSyncedAt: DateTime.now().millisecondsSinceEpoch,
    );

    return SyncRunSummary(
      pulledCount: totalPulled,
      pushedCount: totalPushed,
      newCursor: cursor,
    );
  }

  List<SyncChange> _orderForApply(List<SyncChange> list) {
    int rank(String t) => switch (t) {
          'recurring_rules' => 1,
          'wishlist_items' => 2,
          'transactions' => 3,
          _ => 0,
        };
    return List<SyncChange>.from(list)
      ..sort((a, b) => rank(a.entityType).compareTo(rank(b.entityType)));
  }

  Future<bool> _applyRemoteChange(SyncChange change) {
    switch (change.entityType) {
      case 'recurring_rules':
        return DataBackupService.upsertRecurringRuleLww(db, change.payload);
      case 'wishlist_items':
        return DataBackupService.upsertWishlistItemLww(db, change.payload);
      case 'transactions':
        return DataBackupService.upsertTransactionLww(db, change.payload);
      default:
        return Future.value(false);
    }
  }

  Future<List<SyncChange>> _buildBootstrapChanges() async {
    final changes = <SyncChange>[];
    final rules = await db.select(db.recurringRules).get();
    for (final r in rules) {
      changes.add(SyncChange(
        entityType: 'recurring_rules',
        entityId: r.id,
        operation: r.deletedAt != null ? 'delete' : 'upsert',
        payload: DataBackupService.recurringRuleToJson(r),
        clientUpdatedAt: r.updatedAt,
      ));
    }
    final wishes = await db.select(db.wishlistItems).get();
    for (final w in wishes) {
      changes.add(SyncChange(
        entityType: 'wishlist_items',
        entityId: w.id,
        operation: w.deletedAt != null ? 'delete' : 'upsert',
        payload: DataBackupService.wishlistItemToJson(w),
        clientUpdatedAt: w.updatedAt,
      ));
    }
    final txs = await db.select(db.transactions).get();
    for (final t in txs) {
      changes.add(SyncChange(
        entityType: 'transactions',
        entityId: t.id,
        operation: t.deletedAt != null ? 'delete' : 'upsert',
        payload: DataBackupService.transactionToJson(t),
        clientUpdatedAt: t.updatedAt,
      ));
    }
    return changes;
  }

  Future<List<SyncChange>> _buildOutboxChanges(
    List<SyncOutboxRow> rows,
  ) async {
    // Collapse multiple outbox entries for the same entity into its latest local state
    final uniqueKeys = <(String, String)>{};
    for (final row in rows) {
      uniqueKeys.add((row.entityType, row.entityId));
    }
    final changes = <SyncChange>[];
    for (final (entityType, entityId) in uniqueKeys) {
      if (entityType == 'recurring_rules') {
        final r = await (db.select(db.recurringRules)
              ..where((t) => t.id.equals(entityId)))
            .getSingleOrNull();
        if (r != null) {
          changes.add(SyncChange(
            entityType: entityType,
            entityId: r.id,
            operation: r.deletedAt != null ? 'delete' : 'upsert',
            payload: DataBackupService.recurringRuleToJson(r),
            clientUpdatedAt: r.updatedAt,
          ));
        }
      } else if (entityType == 'wishlist_items') {
        final w = await (db.select(db.wishlistItems)
              ..where((t) => t.id.equals(entityId)))
            .getSingleOrNull();
        if (w != null) {
          changes.add(SyncChange(
            entityType: entityType,
            entityId: w.id,
            operation: w.deletedAt != null ? 'delete' : 'upsert',
            payload: DataBackupService.wishlistItemToJson(w),
            clientUpdatedAt: w.updatedAt,
          ));
        }
      } else if (entityType == 'transactions') {
        final t = await (db.select(db.transactions)
              ..where((t) => t.id.equals(entityId)))
            .getSingleOrNull();
        if (t != null) {
          changes.add(SyncChange(
            entityType: entityType,
            entityId: t.id,
            operation: t.deletedAt != null ? 'delete' : 'upsert',
            payload: DataBackupService.transactionToJson(t),
            clientUpdatedAt: t.updatedAt,
          ));
        }
      }
    }
    return changes;
  }
}
