import 'dart:convert';
import 'dart:typed_data';
import 'package:charset/charset.dart';
import 'package:crypto/crypto.dart';
import 'package:csv/csv.dart';
import '../../core/utils/date_utils.dart';

enum CsvBillSource { wechat, alipay }

extension CsvBillSourceKey on CsvBillSource {
  String get dbKey =>
      this == CsvBillSource.wechat ? 'wechat_csv' : 'alipay_csv';

  String get displayName => this == CsvBillSource.wechat ? '微信账单' : '支付宝账单';
}

enum ImportDuplicateKind { none, exactFingerprint, suspectedManual }

class ParsedCsvTransaction {
  const ParsedCsvTransaction({
    required this.source,
    required this.type,
    required this.amountCents,
    required this.categoryId,
    required this.occurredAt,
    required this.merchant,
    required this.note,
    required this.tradeNo,
    required this.fingerprint,
  });

  final CsvBillSource source;
  final String type; // expense | income
  final int amountCents;
  final String categoryId;
  final DateTime occurredAt;
  final String merchant;
  final String note;
  final String tradeNo;
  final String fingerprint;
}

class ImportPreviewItem {
  const ImportPreviewItem({
    required this.tx,
    required this.duplicateKind,
    required this.defaultSelected,
  });

  final ParsedCsvTransaction tx;
  final ImportDuplicateKind duplicateKind;
  final bool defaultSelected;
}

class DiscoveredRecurringCandidate {
  const DiscoveredRecurringCandidate({
    required this.title,
    required this.amountCents,
    required this.categoryId,
    required this.billingDay,
    required this.monthsSeen,
  });

  final String title;
  final int amountCents;
  final String categoryId;
  final int billingDay;
  final int monthsSeen;
}

class LocalTxSnapshot {
  const LocalTxSnapshot({
    required this.type,
    required this.amountCents,
    required this.occurredAt,
    required this.note,
    required this.categoryId,
  });

  final String type;
  final int amountCents;
  final DateTime occurredAt;
  final String note;
  final String categoryId;
}

class CsvParseResult {
  const CsvParseResult({
    required this.source,
    required this.records,
    required this.skippedNeutralOrClosed,
  });

  final CsvBillSource source;
  final List<ParsedCsvTransaction> records;
  final int skippedNeutralOrClosed;
}

class CsvImportAnalysis {
  const CsvImportAnalysis({
    required this.source,
    required this.fileName,
    required this.items,
    required this.exactDuplicateCount,
    required this.suspectedManualCount,
    required this.skippedNeutralCount,
    required this.discoveredRecurring,
  });

  final CsvBillSource source;
  final String fileName;
  final List<ImportPreviewItem> items;
  final int exactDuplicateCount;
  final int suspectedManualCount;
  final int skippedNeutralCount;
  final List<DiscoveredRecurringCandidate> discoveredRecurring;
}

/// Pure Dart local parser for WeChat Pay (UTF-8) & Alipay (GB18030/GBK/UTF-8) CSVs.
/// Safe to run inside `Isolate.run`.
class CsvBillParser {
  const CsvBillParser._();

  static final _csvCodec = Csv(
    fieldDelimiter: ',',
    autoDetect: false,
    skipEmptyLines: true,
  );

  /// Decodes raw CSV bytes transparently supporting UTF-8 (with/without BOM) and GBK/GB18030.
  static String decodeBillBytes(Uint8List bytes) {
    var data = bytes;
    if (data.length >= 3 &&
        data[0] == 0xEF &&
        data[1] == 0xBB &&
        data[2] == 0xBF) {
      return utf8.decode(data.sublist(3), allowMalformed: true);
    }
    try {
      return utf8.decode(data, allowMalformed: false);
    } on FormatException {
      return gbk.decode(data, allowMalformed: true);
    }
  }

  static String computeFingerprint(String sourceDbKey, String tradeNo) {
    final normalized = '$sourceDbKey|${tradeNo.trim()}';
    return sha256.convert(utf8.encode(normalized)).toString();
  }

  static CsvParseResult parseBytes(Uint8List bytes) {
    final text = decodeBillBytes(bytes);
    return parseString(text);
  }

  static CsvParseResult parseString(String rawText) {
    final normalizedText =
        rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final rows = _csvCodec.decode(normalizedText);

    // 1. Dynamically locate header row & detect platform
    var headerRowIdx = -1;
    var hasAlipayHint = normalizedText.contains('支付宝');
    var hasWechatHint = normalizedText.contains('微信支付');

    for (var i = 0; i < rows.length; i++) {
      final cells = rows[i].map((c) => _cleanCell(c)).toList();
      if (cells.any((c) => c == '交易时间') &&
          cells.any((c) => c == '收/支') &&
          cells.any((c) => c.startsWith('金额'))) {
        headerRowIdx = i;
        if (cells.contains('交易订单号') || cells.contains('交易分类')) {
          hasAlipayHint = true;
        }
        if (cells.contains('交易单号') || cells.contains('当前状态')) {
          hasWechatHint = true;
        }
        break;
      }
    }

    if (headerRowIdx < 0) {
      throw const FormatException('未识别到微信或支付宝账单表头');
    }

    final source = (hasAlipayHint && !hasWechatHint)
        ? CsvBillSource.alipay
        : CsvBillSource.wechat;

    final headers = rows[headerRowIdx].map((c) => _cleanCell(c)).toList();
    int colOf(List<String> aliases) {
      for (final a in aliases) {
        final idx = headers.indexOf(a);
        if (idx >= 0) return idx;
      }
      return -1;
    }

    final idxTime = colOf(['交易时间', '付款时间', '创建时间']);
    final idxDir = colOf(['收/支']);
    final idxAmt = colOf(['金额(元)', '金额（元）', '金额']);
    final idxCounterparty = colOf(['交易对方']);
    final idxProduct = colOf(['商品说明', '商品']);
    final idxPlatformCat = colOf(['交易分类', '交易类型']);
    final idxStatus = colOf(['当前状态', '交易状态']);
    final idxTradeNo = colOf(['交易单号', '交易订单号']);

    String cell(List<dynamic> row, int idx) {
      if (idx < 0 || idx >= row.length) return '';
      return _cleanCell(row[idx]);
    }

    final records = <ParsedCsvTransaction>[];
    var skippedNeutral = 0;

    for (var i = headerRowIdx + 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.length < 4) continue;

      final timeStr = cell(row, idxTime);
      final occurredAt = _parseDateTime(timeStr);
      if (occurredAt == null) continue;

      final dir = cell(row, idxDir);
      final status = cell(row, idxStatus);

      // Filter neutral transfers / closed / full refunds
      if (dir != '支出' && dir != '收入') {
        skippedNeutral++;
        continue;
      }
      if (status.contains('交易关闭') ||
          status.contains('已全额退款') ||
          status.contains('全额退款') ||
          (dir == '支出' && status.contains('退款成功'))) {
        skippedNeutral++;
        continue;
      }

      final amountCents = _parseAmountCents(cell(row, idxAmt));
      if (amountCents <= 0) {
        skippedNeutral++;
        continue;
      }

      final type = dir == '收入' ? 'income' : 'expense';
      final merchant = cell(row, idxCounterparty);
      final product = cell(row, idxProduct);
      final platformCat = cell(row, idxPlatformCat);
      var tradeNo = cell(row, idxTradeNo);
      if (tradeNo.isEmpty) {
        tradeNo = '${occurredAt.millisecondsSinceEpoch}|$amountCents|$merchant';
      }

      final note = _buildCleanNote(merchant, product);
      final categoryId = _mapCategoryId(
        type: type,
        platformCat: platformCat,
        merchant: merchant,
        product: product,
      );

      records.add(ParsedCsvTransaction(
        source: source,
        type: type,
        amountCents: amountCents,
        categoryId: categoryId,
        occurredAt: occurredAt,
        merchant: merchant.isNotEmpty ? merchant : note,
        note: note,
        tradeNo: tradeNo,
        fingerprint: computeFingerprint(source.dbKey, tradeNo),
      ));
    }

    return CsvParseResult(
      source: source,
      records: records,
      skippedNeutralOrClosed: skippedNeutral,
    );
  }

  /// Runs double-layer dedup (SHA-256 exact + same-day manual soft check)
  /// and discovers recurring subscriptions across consecutive months.
  static CsvImportAnalysis analyzeForImport({
    required CsvParseResult parsed,
    required String fileName,
    required Set<String> existingFingerprints,
    required List<LocalTxSnapshot> existingLocalTxs,
    required Set<String> existingRecurringKeys,
  }) {
    final seenInBatch = <String>{};
    final items = <ImportPreviewItem>[];
    var exactDupCount = 0;
    var suspectedCount = 0;

    // Index existing local transactions by (type|YYYY-MM-DD|amountCents)
    final manualKeys = <String>{};
    for (final tx in existingLocalTxs) {
      manualKeys.add('${tx.type}|${dayKeyOf(tx.occurredAt)}|${tx.amountCents}');
    }

    for (final rec in parsed.records) {
      if (existingFingerprints.contains(rec.fingerprint) ||
          !seenInBatch.add(rec.fingerprint)) {
        exactDupCount++;
        continue;
      }

      final softKey =
          '${rec.type}|${dayKeyOf(rec.occurredAt)}|${rec.amountCents}';
      if (manualKeys.contains(softKey)) {
        suspectedCount++;
        items.add(ImportPreviewItem(
          tx: rec,
          duplicateKind: ImportDuplicateKind.suspectedManual,
          defaultSelected: false,
        ));
      } else {
        items.add(ImportPreviewItem(
          tx: rec,
          duplicateKind: ImportDuplicateKind.none,
          defaultSelected: true,
        ));
      }
    }

    // Potential recurring discovery: same normalized title + exact amount in >= 2 distinct months
    final patternMap = <String, _RecurringPatternAcc>{};
    void observe(
      String title,
      int amountCents,
      String categoryId,
      DateTime occurredAt,
    ) {
      final norm = title.trim().toLowerCase();
      if (norm.isEmpty || amountCents <= 0) return;
      final key = '$norm|$amountCents';
      if (existingRecurringKeys.contains(key)) return;
      final acc = patternMap.putIfAbsent(
        key,
        () => _RecurringPatternAcc(
          title: title.trim(),
          amountCents: amountCents,
          categoryId: categoryId,
          latestDate: occurredAt,
        ),
      );
      acc.months.add(monthKeyOf(occurredAt));
      if (occurredAt.isAfter(acc.latestDate)) {
        acc.latestDate = occurredAt;
      }
    }

    for (final it in items) {
      if (it.tx.type == 'expense') {
        observe(it.tx.note, it.tx.amountCents, it.tx.categoryId,
            it.tx.occurredAt);
      }
    }
    for (final local in existingLocalTxs) {
      if (local.type == 'expense') {
        observe(local.note, local.amountCents, local.categoryId,
            local.occurredAt);
      }
    }

    // Only suggest patterns that actually appear in this CSV import batch
    final batchKeys = items
        .where((i) => i.tx.type == 'expense')
        .map((i) => '${i.tx.note.trim().toLowerCase()}|${i.tx.amountCents}')
        .toSet();

    final discovered = patternMap.entries
        .where((e) => e.value.months.length >= 2 && batchKeys.contains(e.key))
        .map((e) => DiscoveredRecurringCandidate(
              title: e.value.title,
              amountCents: e.value.amountCents,
              categoryId: e.value.categoryId,
              billingDay: e.value.latestDate.day,
              monthsSeen: e.value.months.length,
            ))
        .toList()
      ..sort((a, b) => b.amountCents.compareTo(a.amountCents));

    return CsvImportAnalysis(
      source: parsed.source,
      fileName: fileName,
      items: items,
      exactDuplicateCount: exactDupCount,
      suspectedManualCount: suspectedCount,
      skippedNeutralCount: parsed.skippedNeutralOrClosed,
      discoveredRecurring: discovered,
    );
  }

  static String _cleanCell(dynamic v) {
    return v
        .toString()
        .replaceAll('\uFEFF', '')
        .replaceAll('\t', '')
        .trim();
  }

  static DateTime? _parseDateTime(String raw) {
    final s = raw.trim().replaceAll('/', '-');
    final direct = DateTime.tryParse(s);
    if (direct != null) return direct;
    final m = RegExp(r'(\d{4})-(\d{1,2})-(\d{1,2})(?:\s+(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?')
        .firstMatch(s);
    if (m == null) return null;
    return DateTime(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
      int.tryParse(m.group(4) ?? '') ?? 12,
      int.tryParse(m.group(5) ?? '') ?? 0,
      int.tryParse(m.group(6) ?? '') ?? 0,
    );
  }

  static int _parseAmountCents(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[¥￥,\s]'), '');
    final v = double.tryParse(cleaned);
    if (v == null || v <= 0) return 0;
    return (v * 100).round();
  }

  static String _buildCleanNote(String merchant, String product) {
    final m = merchant.trim();
    final p = product.trim();
    if (m.isEmpty) return p.isEmpty ? '账单导入' : p;
    if (p.isEmpty || p == '/' || p == m || p.contains(m)) {
      return m.length > 24 ? m.substring(0, 24) : m;
    }
    return m.length > 20 ? m.substring(0, 20) : m;
  }

  static String _mapCategoryId({
    required String type,
    required String platformCat,
    required String merchant,
    required String product,
  }) {
    final combined = '$platformCat $merchant $product';
    if (type == 'income') {
      if (RegExp(r'工资|薪资|薪酬').hasMatch(combined)) return 'i_salary';
      if (RegExp(r'奖金|红包|补贴').hasMatch(combined)) return 'i_bonus';
      return 'i_other';
    }
    if (RegExp(r'咖啡|拿铁|美式|星巴克|瑞幸|喜茶|霸王茶姬|奶茶|甜品|零食').hasMatch(combined)) {
      return 'c_drink';
    }
    if (RegExp(r'超市|山姆|盒马|便利店|日用|百货|家居|宜家').hasMatch(combined)) {
      return 'c_daily';
    }
    if (RegExp(r'会员|订阅|话费|流量|宽带|云盘|iCloud|Apple Music|QQ音乐|网易云')
        .hasMatch(combined)) {
      return 'c_comm';
    }
    if (RegExp(r'房租|水费|电费|燃气|物业|缴费').hasMatch(combined)) return 'c_housing';
    if (RegExp(r'地铁|打车|滴滴|高德|公交|铁路|12306|出行|交通|加油|停车').hasMatch(combined)) {
      return 'c_transit';
    }
    if (RegExp(r'医院|药房|体检|医疗|挂号').hasMatch(combined)) return 'c_health';
    if (RegExp(r'电影|演出|游戏|Steam|娱乐|休闲').hasMatch(combined)) return 'c_fun';
    if (RegExp(r'数码|苹果|Apple Store|键盘|耳机|电子').hasMatch(combined)) {
      return 'c_tech';
    }
    if (RegExp(r'火锅|烧烤|自助|聚餐|居酒屋|酒吧').hasMatch(combined)) return 'c_dining';
    if (RegExp(r'餐饮|外卖|美团|饿了么|美食|早餐|午餐|晚餐|面|饭').hasMatch(combined)) {
      return 'c_food';
    }
    if (RegExp(r'淘宝|京东|拼多多|服饰|购物|商城|优衣库').hasMatch(combined)) {
      return 'c_shop';
    }
    return 'c_other';
  }

  /// Built-in sample WeChat CSV for zero-file hands-on preview.
  static String buildSampleWechatCsv({DateTime? now}) {
    final ref = now ?? DateTime.now();
    final cur = DateTime(ref.year, ref.month, ref.day.clamp(1, 28), 11, 20);
    final prev = DateTime(ref.year, ref.month - 1, 20, 10, 5);
    String fmt(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:00';

    return '''
微信支付账单明细,,,,,,,,
昵称：[Worthly用户],,,,,,,,
----------------------微信支付账单明细列表--------------------,,,,,,,,
交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号
${fmt(cur)},商户消费,山姆会员商店,日用采购,支出,¥236.00,零钱,支付成功,420000100001
${fmt(cur.subtract(const Duration(hours: 2)))},商户消费,瑞幸咖啡,生椰拿铁,支出,¥18.50,零钱,支付成功,420000100002
${fmt(cur.subtract(const Duration(days: 1)))},商户消费,音乐会员,连续包月,支出,¥18.00,零钱,支付成功,420000100003
${fmt(prev)},商户消费,音乐会员,连续包月,支出,¥18.00,零钱,支付成功,420000100004
${fmt(cur)},零钱提现,零钱提现,/,/,¥500.00,零钱,已到账,420000100005
''';
  }
}

class _RecurringPatternAcc {
  _RecurringPatternAcc({
    required this.title,
    required this.amountCents,
    required this.categoryId,
    required this.latestDate,
  });

  final String title;
  final int amountCents;
  final String categoryId;
  DateTime latestDate;
  final Set<String> months = {};
}
