class ParsedExpenseDraft {
  const ParsedExpenseDraft({
    required this.amountCents,
    required this.categoryId,
    required this.note,
    required this.occurredAt,
    required this.cycle,
  });

  final int amountCents;
  final String categoryId;
  final String note;
  final DateTime occurredAt;

  /// `once` | `monthly` | `yearly`
  final String cycle;
}

class QuickExpressionParser {
  const QuickExpressionParser._();

  static final _tokenRegex = RegExp(r'[+\-]?[\d.]+');
  static final _splitRegex = RegExp(r'[，,。；;\n]+');
  static final _amountRegex =
      RegExp(r'(\d+(?:\.\d{1,2})?)\s*(?:元|块|rmb|¥)?', caseSensitive: false);
  static final _stripWordsRegex = RegExp(r'昨天|前天|今天|每月|每年|花[了]?');

  /// Evaluates simple keypad arithmetic expressions like `38.5+12.5-3`.
  static int evalExprToCents(String expr) {
    final clean = expr.replaceAll(RegExp(r'[^\d.+\-]'), '');
    if (clean.isEmpty) return 0;
    final matches = _tokenRegex.allMatches(clean);
    var sum = 0.0;
    for (final m in matches) {
      final v = double.tryParse(m.group(0) ?? '');
      if (v != null) sum += v;
    }
    if (sum <= 0) return 0;
    return (sum * 100).round();
  }

  /// Local zero-latency multi-expense parser (also used silently when offline).
  static List<ParsedExpenseDraft> parseNaturalSentence(
    String input, {
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final parts =
        input.split(_splitRegex).map((s) => s.trim()).where((s) => s.isNotEmpty);
    final results = <ParsedExpenseDraft>[];

    for (final part in parts) {
      final match = _amountRegex.firstMatch(part);
      if (match == null) continue;
      final value = double.tryParse(match.group(1) ?? '');
      if (value == null || value <= 0) continue;
      final cents = (value * 100).round();

      var occurred = ref;
      if (part.contains('前天')) {
        occurred = ref.subtract(const Duration(days: 2));
      } else if (part.contains('昨天')) {
        occurred = ref.subtract(const Duration(days: 1));
      }

      var cycle = 'once';
      if (RegExp(r'每年|年付|包年').hasMatch(part)) {
        cycle = 'yearly';
      } else if (RegExp(r'每月|月付|订阅').hasMatch(part)) {
        cycle = 'monthly';
      }

      final catId = _guessCategoryId(part);
      final cleanedNote = part
          .replaceAll(_amountRegex, '')
          .replaceAll(_stripWordsRegex, '')
          .trim();

      results.add(ParsedExpenseDraft(
        amountCents: cents,
        categoryId: catId,
        note: cleanedNote.isNotEmpty ? cleanedNote : _fallbackCatName(catId),
        occurredAt: occurred,
        cycle: cycle,
      ));
    }

    return results;
  }

  static String _guessCategoryId(String text) {
    if (RegExp(r'咖啡|拿铁|美式|星巴克|库迪|奶茶|瑞幸|喜茶|零食|甜品|果茶').hasMatch(text)) {
      return 'c_drink';
    }
    if (RegExp(r'面|饭|早餐|午餐|晚餐|外卖|食堂|包子|沙拉').hasMatch(text)) return 'c_food';
    if (RegExp(r'地铁|打车|滴滴|公交|高铁|油费|停车').hasMatch(text)) return 'c_transit';
    if (RegExp(r'聚餐|烧烤|火锅|请客|自助|酒吧').hasMatch(text)) return 'c_dining';
    if (RegExp(r'会员|话费|流量|云盘|订阅|宽带').hasMatch(text)) return 'c_comm';
    if (RegExp(r'房租|水费|电费|燃气|物业').hasMatch(text)) return 'c_housing';
    if (RegExp(r'药|医院|体检|挂号|牙科').hasMatch(text)) return 'c_health';
    if (RegExp(r'电影|演出|游戏|ktv|密室').hasMatch(text)) return 'c_fun';
    if (RegExp(r'键盘|耳机|手机|电脑|充电|数码|挂灯').hasMatch(text)) return 'c_tech';
    if (RegExp(r'超市|纸巾|洗衣|日用|家居|山姆|盒马').hasMatch(text)) return 'c_daily';
    if (RegExp(r'书|衣服|鞋|淘宝|京东|买|围巾|收纳').hasMatch(text)) return 'c_shop';
    return 'c_other';
  }

  static String _fallbackCatName(String catId) {
    switch (catId) {
      case 'c_food':
        return '三餐日食';
      case 'c_drink':
        return '饮品零食';
      case 'c_transit':
        return '交通通勤';
      case 'c_dining':
        return '社交聚餐';
      case 'c_comm':
        return '通讯订阅';
      case 'c_housing':
        return '住房水电';
      case 'c_health':
        return '医疗健康';
      case 'c_fun':
        return '休闲娱乐';
      case 'c_tech':
        return '数码影音';
      case 'c_daily':
        return '日用居家';
      case 'c_shop':
        return '网购好物';
      default:
        return '其他消费';
    }
  }
}
