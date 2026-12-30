import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/core/database/app_database.dart';
import 'package:worthly/features/auto_record/auto_record_bridge.dart';
import 'package:worthly/features/auto_record/payment_notification_parser.dart';

void main() {
  group('PaymentNotificationParser', () {
    final baseTime = DateTime(2026, 12, 30, 12, 15).millisecondsSinceEpoch;

    test('parses WeChat Pay expense and ignores normal WeChat chat messages',
        () {
      final paid = PaymentNotificationParser.parse(
        RawCapturedNotification(
          id: 'n1',
          packageName: 'com.tencent.mm',
          title: '微信支付',
          text: '已支付¥18.50，收款方：瑞幸咖啡',
          postedAtMs: baseTime,
        ),
      );
      expect(paid, isNotNull);
      expect(paid!.type, 'expense');
      expect(paid.amountCents, 1850);
      expect(paid.note, '瑞幸咖啡');
      expect(paid.categoryId, 'c_drink');

      // Ordinary friend chat message mentioning money MUST be ignored
      final friendChat = PaymentNotificationParser.parse(
        RawCapturedNotification(
          id: 'n2',
          packageName: 'com.tencent.mm',
          title: '张三',
          text: '刚才花了50元买了水果，晚上一起吃',
          postedAtMs: baseTime,
        ),
      );
      expect(friendChat, isNull);
    });

    test('parses WeChat Pay receipt (income) accurately', () {
      final income = PaymentNotificationParser.parse(
        RawCapturedNotification(
          id: 'n3',
          packageName: 'com.tencent.mm',
          title: '微信收款助手',
          text: '微信支付收款128.00元',
          postedAtMs: baseTime,
        ),
      );
      expect(income, isNotNull);
      expect(income!.type, 'income');
      expect(income.amountCents, 12800);
    });

    test('parses Alipay expense, Huabei payment, and skips neutral YuEBao', () {
      final alipay = PaymentNotificationParser.parse(
        RawCapturedNotification(
          id: 'n4',
          packageName: 'com.eg.android.AlipayGphone',
          title: '支付宝通知',
          text: '成功向美团外卖付款36.80元',
          postedAtMs: baseTime,
        ),
      );
      expect(alipay, isNotNull);
      expect(alipay!.type, 'expense');
      expect(alipay.amountCents, 3680);
      expect(alipay.note, '美团外卖');
      expect(alipay.categoryId, 'c_food');

      final neutral = PaymentNotificationParser.parse(
        RawCapturedNotification(
          id: 'n5',
          packageName: 'com.eg.android.AlipayGphone',
          title: '支付宝通知',
          text: '你已成功转入余额宝1000.00元',
          postedAtMs: baseTime,
        ),
      );
      expect(neutral, isNull);
    });

    test('parses bank SMS without confusing balance, card tail, or date', () {
      final sms = PaymentNotificationParser.parse(
        RawCapturedNotification(
          id: 'n6',
          packageName: 'com.miui.sms',
          title: '95555',
          text: '【招商银行】您尾号8888的储蓄卡12月30日消费人民币298.50元，商户：山姆会员商店，余额12345.67元。',
          postedAtMs: baseTime,
        ),
      );
      expect(sms, isNotNull);
      expect(sms!.type, 'expense');
      expect(sms.amountCents, 29850);
      expect(sms.note, '山姆会员商店');
      expect(sms.categoryId, 'c_daily');

      // OTP SMS MUST be rejected
      final otp = PaymentNotificationParser.parse(
        RawCapturedNotification(
          id: 'n7',
          packageName: 'com.miui.sms',
          title: '95555',
          text: '【招商银行】验证码382910，您正在支付188.00元，请勿泄露给他人。',
          postedAtMs: baseTime,
        ),
      );
      expect(otp, isNull);
    });

    test('deduplicates cross-channel WeChat + bank SMS echo within 2 minutes',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      addTearDown(db.close);

      final wechat = PaymentNotificationParser.parse(
        RawCapturedNotification(
          id: 'e1',
          packageName: 'com.tencent.mm',
          title: '微信支付',
          text: '微信支付凭证：付款金额28.00元，收款方：瑞幸咖啡',
          postedAtMs: baseTime,
        ),
      )!;

      final bankEcho = PaymentNotificationParser.parse(
        RawCapturedNotification(
          id: 'e2',
          packageName: 'com.cmbchina.pb',
          title: '动账通知',
          text: '您尾号6666一卡通消费人民币28.00元，余额9000.00元',
          postedAtMs: baseTime + 5000, // 5 seconds later
        ),
      )!;

      final first = await db.addAutoRecordedTransaction(
        type: wechat.type,
        amountCents: wechat.amountCents,
        categoryId: wechat.categoryId,
        occurredAt: wechat.occurredAt,
        note: wechat.note,
        externalFingerprint: wechat.fingerprint,
      );
      expect(first.skippedDuplicate, isFalse);
      expect(first.txId, isNotNull);

      final second = await db.addAutoRecordedTransaction(
        type: bankEcho.type,
        amountCents: bankEcho.amountCents,
        categoryId: bankEcho.categoryId,
        occurredAt: bankEcho.occurredAt,
        note: bankEcho.note,
        externalFingerprint: bankEcho.fingerprint,
      );
      expect(second.skippedDuplicate, isTrue);

      final all = await db.getActiveTransactions();
      expect(all.length, 1);
      expect(all.first.note, '瑞幸咖啡');
      expect(all.first.source, 'auto_notification');
    });

    test('drainAndProcess handles auto mode, confirm mode dedup, and Drift v5',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      addTearDown(db.close);

      await db.updatePreferences(
        autoRecordEnabled: true,
        autoRecordMode: 'confirm',
      );
      final prefs = await db.getPreferences();
      expect(prefs?.autoRecordEnabled, isTrue);
      expect(prefs?.autoRecordMode, 'confirm');

      final rawBatch = [
        RawCapturedNotification(
          id: 'b1',
          packageName: 'com.tencent.mm',
          title: '微信支付',
          text: '已支付¥42.00，收款方：星巴克',
          postedAtMs: baseTime,
        ),
        RawCapturedNotification(
          id: 'b2',
          packageName: 'com.cmbchina.pb',
          title: '动账通知',
          text: '您尾号8888储蓄卡消费人民币42.00元，余额8000.00元',
          postedAtMs: baseTime + 4000,
        ),
      ];

      // In confirm mode, collapses WeChat + bank echo into 1 pending confirmation
      final confirmSummary = await AutoRecordBridge.instance.drainAndProcess(
        db,
        enabled: true,
        mode: 'confirm',
        overrideRaw: rawBatch,
      );
      expect(confirmSummary.recordedCount, 0);
      expect(confirmSummary.pendingConfirmations.length, 1);
      expect(confirmSummary.skippedDuplicates, 1);
      expect(confirmSummary.pendingConfirmations.first.amountCents, 4200);

      // In auto mode, writes 1 transaction and skips echo duplicate
      final autoSummary = await AutoRecordBridge.instance.drainAndProcess(
        db,
        enabled: true,
        mode: 'auto',
        overrideRaw: rawBatch,
      );
      expect(autoSummary.recordedCount, 1);
      expect(autoSummary.skippedDuplicates, 1);
      expect(autoSummary.lastRecorded?.note, '星巴克');
    });
  });
}
