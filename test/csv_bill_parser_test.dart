import 'dart:typed_data';
import 'package:charset/charset.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/core/database/app_database.dart';
import 'package:worthly/features/import_csv/csv_bill_parser.dart';

void main() {
  group('CsvBillParser', () {
    test('parses UTF-8 WeChat CSV, skips neutral rows, and discovers recurring',
        () {
      final raw = CsvBillParser.buildSampleWechatCsv(
        now: DateTime(2026, 12, 29, 12, 0),
      );
      final parsed = CsvBillParser.parseString(raw);
      expect(parsed.source, CsvBillSource.wechat);
      expect(parsed.records.length, 4);
      expect(parsed.skippedNeutralOrClosed, 1); // 零钱提现 /
      expect(parsed.records[0].categoryId, 'c_daily'); // 山姆会员商店
      expect(parsed.records[1].categoryId, 'c_drink'); // 瑞幸咖啡

      final analysis = CsvBillParser.analyzeForImport(
        parsed: parsed,
        fileName: 'wechat.csv',
        existingFingerprints: {parsed.records[0].fingerprint}, // exact dup
        existingLocalTxs: [
          LocalTxSnapshot(
            type: 'expense',
            amountCents: 1850,
            occurredAt: parsed.records[1].occurredAt,
            note: '瑞幸',
            categoryId: 'c_drink',
          ),
        ],
        existingRecurringKeys: const {},
      );

      expect(analysis.exactDuplicateCount, 1);
      expect(analysis.suspectedManualCount, 1);
      expect(analysis.items.length, 3);
      // Suspected manual duplicate must be unchecked by default
      final coffeeItem = analysis.items
          .firstWhere((i) => i.tx.amountCents == 1850);
      expect(coffeeItem.duplicateKind, ImportDuplicateKind.suspectedManual);
      expect(coffeeItem.defaultSelected, isFalse);

      // 音乐会员 ¥18 appeared in Nov & Dec -> discovered as recurring!
      expect(analysis.discoveredRecurring.length, 1);
      expect(analysis.discoveredRecurring.first.title, '音乐会员');
      expect(analysis.discoveredRecurring.first.amountCents, 1800);
    });

    test('decodes GBK/GB18030 Alipay CSV cleanly and filters closed/neutral rows',
        () {
      const alipayText = '''
支付宝交易记录明细查询,,,,,,,,
---------------------------------,,,,,,,,
交易时间,交易分类,交易对方,对方账号,商品说明,收/支,金额,收/付款方式,交易状态,交易订单号
2026-12-28 19:20:00,餐饮美食,海底捞火锅,hdl@alipay.com,晚餐聚餐,支出,268.00,花呗,交易成功,202612280001
2026-12-28 14:00:00,理财,余额宝,yeb@alipay.com,转入,不计收支,1000.00,银行卡,交易成功,202612280002
2026-12-27 10:00:00,服饰装扮,优衣库,uniqlo@alipay.com,外套,支出,299.00,花呗,交易关闭,202612270003
2026-12-26 09:00:00,交通出行,地铁出行,metro@alipay.com,早高峰通勤,支出,6.00,零钱,交易成功,202612260004
''';
      final gbkBytes = Uint8List.fromList(gbk.encode(alipayText));
      final parsed = CsvBillParser.parseBytes(gbkBytes);

      expect(parsed.source, CsvBillSource.alipay);
      expect(parsed.records.length, 2);
      expect(parsed.skippedNeutralOrClosed, 2);
      expect(parsed.records[0].note, '海底捞火锅');
      expect(parsed.records[0].amountCents, 26800);
      expect(parsed.records[0].categoryId, 'c_dining');
      expect(parsed.records[1].categoryId, 'c_transit');
    });

    test('atomic DB commit writes ImportBatches, transactions, and recurring rule',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized(seedDemoIfEmpty: false);
      addTearDown(db.close);

      final parsed = CsvBillParser.parseString(
        CsvBillParser.buildSampleWechatCsv(now: DateTime(2026, 12, 29, 12, 0)),
      );
      final res = await db.commitCsvImportBatch(
        source: parsed.source.dbKey,
        fileName: 'wechat.csv',
        skippedDuplicateCount: 1,
        items: parsed.records
            .map((r) => (
                  type: r.type,
                  amountCents: r.amountCents,
                  categoryId: r.categoryId,
                  occurredAt: r.occurredAt,
                  note: r.note,
                  externalFingerprint: r.fingerprint,
                ))
            .toList(),
        newRecurringRules: const [
          (
            title: '音乐会员',
            amountCents: 1800,
            categoryId: 'c_comm',
            billingDay: 28,
          ),
        ],
      );

      expect(res.importedCount, 4);
      expect(res.createdRecurringCount, 1);

      final fps = await db.getExistingFingerprints();
      expect(fps.length, 4);
      final batches = await db.select(db.importBatches).get();
      expect(batches.length, 1);
      expect(batches.first.fileName, 'wechat.csv');
    });
  });
}
