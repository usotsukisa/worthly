sealed class WorthlyDeepLink {
  const WorthlyDeepLink();
}

/// Opens manual quick-entry sheet immediately (used by Home/Lock-screen Widget).
class QuickEntryDeepLink extends WorthlyDeepLink {
  const QuickEntryDeepLink({this.aiMode = false});

  final bool aiMode;
}

/// Opens 1-second pre-filled confirmation sheet (used by iOS Shortcuts, Android deep links, and auto-record confirmation).
class QuickAddDeepLink extends WorthlyDeepLink {
  const QuickAddDeepLink({
    required this.amountCents,
    required this.note,
    required this.categoryId,
    required this.type,
    required this.cycle,
    this.occurredAt,
    this.source = 'shortcut',
    this.externalFingerprint,
  });

  final int amountCents;
  final String note;
  final String categoryId;
  final String type; // expense | income
  final String cycle; // once | monthly | yearly
  final DateTime? occurredAt;
  final String source;
  final String? externalFingerprint;
}

/// Parses `worthly://` URLs from iOS Shortcuts, Android intents, and Home Widgets.
class DeepLinkParser {
  const DeepLinkParser._();

  static const String sampleQuickAddUrl =
      'worthly://quick-add?amount=18.5&merchant=%E7%91%9E%E5%B9%B8%E5%92%96%E5%95%A1';

  static WorthlyDeepLink? parse(Uri uri) {
    if (uri.scheme.toLowerCase() != 'worthly') return null;

    final action = uri.host.isNotEmpty
        ? uri.host.toLowerCase()
        : (uri.pathSegments.isNotEmpty ? uri.pathSegments.first.toLowerCase() : '');

    if (action == 'quick-entry') {
      return const QuickEntryDeepLink(aiMode: false);
    }
    if (action == 'voice-entry') {
      return const QuickEntryDeepLink(aiMode: true);
    }
    if (action == 'quick-add') {
      final params = uri.queryParameters;
      final rawAmount = (params['amount'] ?? '').replaceAll(RegExp(r'[¥￥,\s]'), '');
      final parsedAmount = double.tryParse(rawAmount);
      if (parsedAmount == null || parsedAmount <= 0) {
        return const QuickEntryDeepLink(aiMode: false);
      }
      final amountCents = (parsedAmount * 100).round();
      final type = params['type'] == 'income' ? 'income' : 'expense';
      final rawCycle = params['cycle'] ?? 'once';
      final cycle = (rawCycle == 'monthly' || rawCycle == 'yearly')
          ? rawCycle
          : 'once';
      final merchant = (params['merchant'] ?? params['note'] ?? '').trim();
      final rawCat = (params['category'] ?? '').trim();
      final categoryId = _resolveCategoryId(
        rawCat: rawCat,
        merchant: merchant,
        type: type,
      );

      return QuickAddDeepLink(
        amountCents: amountCents,
        note: merchant,
        categoryId: categoryId,
        type: type,
        cycle: cycle,
      );
    }

    return null;
  }

  static String _resolveCategoryId({
    required String rawCat,
    required String merchant,
    required String type,
  }) {
    const validIds = {
      'c_food',
      'c_drink',
      'c_transit',
      'c_shop',
      'c_dining',
      'c_daily',
      'c_tech',
      'c_fun',
      'c_housing',
      'c_health',
      'c_comm',
      'c_other',
      'i_salary',
      'i_side',
      'i_bonus',
      'i_other',
    };
    if (validIds.contains(rawCat)) return rawCat;

    const nameMap = {
      '三餐日食': 'c_food',
      '饮品零食': 'c_drink',
      '交通通勤': 'c_transit',
      '网购好物': 'c_shop',
      '社交聚餐': 'c_dining',
      '日用居家': 'c_daily',
      '数码影音': 'c_tech',
      '休闲娱乐': 'c_fun',
      '住房水电': 'c_housing',
      '医疗健康': 'c_health',
      '通讯订阅': 'c_comm',
      '其他消费': 'c_other',
      '工资': 'i_salary',
      '兼职': 'i_side',
      '奖金': 'i_bonus',
    };
    if (nameMap.containsKey(rawCat)) return nameMap[rawCat]!;

    if (type == 'income') return 'i_other';
    final text = '$rawCat $merchant';
    if (RegExp(r'咖啡|拿铁|美式|星巴克|瑞幸|喜茶|奶茶|零食').hasMatch(text)) return 'c_drink';
    if (RegExp(r'面|饭|外卖|美团|饿了么|麦当劳|肯德基').hasMatch(text)) return 'c_food';
    if (RegExp(r'地铁|打车|滴滴|公交|铁路|加油').hasMatch(text)) return 'c_transit';
    if (RegExp(r'会员|订阅|话费|云盘|iCloud').hasMatch(text)) return 'c_comm';
    if (RegExp(r'超市|山姆|盒马|便利店|宜家').hasMatch(text)) return 'c_daily';
    if (RegExp(r'淘宝|京东|拼多多|优衣库').hasMatch(text)) return 'c_shop';
    return 'c_other';
  }
}
