import 'dart:io';
import 'package:flutter/services.dart';
import '../../core/database/app_database.dart';
import 'payment_notification_parser.dart';

class AutoRecordDrainSummary {
  const AutoRecordDrainSummary({
    required this.recordedCount,
    required this.skippedDuplicates,
    required this.pendingConfirmations,
    this.lastRecorded,
    this.lastRecordedId,
  });

  final int recordedCount;
  final int skippedDuplicates;
  final List<ParsedPaymentNotification> pendingConfirmations;
  final ParsedPaymentNotification? lastRecorded;
  final String? lastRecordedId;
}

/// Cross-platform bridge to Android's local NotificationListenerService.
/// Safely degrades to no-op on iOS, desktop, and headless tests.
class AutoRecordBridge {
  AutoRecordBridge._();

  static final AutoRecordBridge instance = AutoRecordBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.worthly.worthly/auto_record');

  VoidCallback? _onPendingCapture;
  bool _handlerBound = false;

  bool get isAndroid => !Platform.environment.containsKey('FLUTTER_TEST') && Platform.isAndroid;

  void setOnPendingCapture(VoidCallback? callback) {
    _onPendingCapture = callback;
    if (!_handlerBound && isAndroid) {
      _handlerBound = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onPendingCapture') {
          _onPendingCapture?.call();
        }
      });
    }
  }

  Future<bool> hasNotificationPermission() async {
    if (!isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('hasNotificationPermission');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openNotificationSettings() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openNotificationSettings');
    } catch (_) {}
  }

  Future<void> openAppDetailsSettings() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openAppDetailsSettings');
    } catch (_) {}
  }

  Future<void> syncConfig({
    required bool enabled,
    required String mode,
  }) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setConfig', {
        'enabled': enabled,
        'mode': mode,
      });
    } catch (_) {}
  }

  Future<List<RawCapturedNotification>> drainPending() async {
    if (!isAndroid) return const [];
    try {
      final list = await _channel.invokeMethod<List<Object?>>('drainPending');
      if (list == null) return const [];
      return list
          .whereType<Map<Object?, Object?>>()
          .map(RawCapturedNotification.fromMap)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Drains pending Android payment notifications and either auto-commits them
  /// or returns parsed items for 1-tap user confirmation depending on [mode].
  Future<AutoRecordDrainSummary> drainAndProcess(
    AppDatabase db, {
    required bool enabled,
    required String mode,
    List<RawCapturedNotification>? overrideRaw,
  }) async {
    if (!enabled) {
      return const AutoRecordDrainSummary(
        recordedCount: 0,
        skippedDuplicates: 0,
        pendingConfirmations: [],
      );
    }

    final rawList = overrideRaw ?? await drainPending();
    if (rawList.isEmpty) {
      return const AutoRecordDrainSummary(
        recordedCount: 0,
        skippedDuplicates: 0,
        pendingConfirmations: [],
      );
    }

    var recordedCount = 0;
    var skippedDuplicates = 0;
    ParsedPaymentNotification? lastRecorded;
    String? lastRecordedId;
    final confirmations = <ParsedPaymentNotification>[];

    final seenConfirmFingerprints = <String>{};

    for (final raw in rawList) {
      final parsed = PaymentNotificationParser.parse(raw);
      if (parsed == null) continue;

      if (mode == 'confirm') {
        if (!seenConfirmFingerprints.add(parsed.fingerprint)) {
          skippedDuplicates++;
          continue;
        }
        final isBatchEcho = confirmations.any((c) =>
            c.type == parsed.type &&
            c.amountCents == parsed.amountCents &&
            (c.occurredAt.difference(parsed.occurredAt).inSeconds).abs() <=
                120);
        if (isBatchEcho) {
          skippedDuplicates++;
          continue;
        }
        confirmations.add(parsed);
      } else {
        final res = await db.addAutoRecordedTransaction(
          type: parsed.type,
          amountCents: parsed.amountCents,
          categoryId: parsed.categoryId,
          occurredAt: parsed.occurredAt,
          note: parsed.note,
          externalFingerprint: parsed.fingerprint,
        );
        if (res.skippedDuplicate) {
          skippedDuplicates++;
        } else {
          recordedCount++;
          lastRecorded = parsed;
          lastRecordedId = res.txId;
        }
      }
    }

    return AutoRecordDrainSummary(
      recordedCount: recordedCount,
      skippedDuplicates: skippedDuplicates,
      pendingConfirmations: confirmations,
      lastRecorded: lastRecorded,
      lastRecordedId: lastRecordedId,
    );
  }
}
