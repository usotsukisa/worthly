import 'dart:convert';
import 'package:crypto/crypto.dart';

class RawCapturedNotification {
  const RawCapturedNotification({
    required this.id,
    required this.packageName,
    required this.title,
    required this.text,
    required this.postedAtMs,
  });

  final String id;
  final String packageName;
  final String title;
  final String text;
  final int postedAtMs;

  factory RawCapturedNotification.fromMap(Map<Object?, Object?> map) {
    return RawCapturedNotification(
      id: (map['id'] ?? '').toString(),
      packageName: (map['packageName'] ?? '').toString(),
      title: (map['title'] ?? '').toString(),
      text: (map['text'] ?? '').toString(),
      postedAtMs: (map['postedAt'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}

class ParsedPaymentNotification {
  const ParsedPaymentNotification({
    required this.type, // expense | income
    required this.amountCents,
    required this.categoryId,
    required this.note,
    required this.channelLabel,
    required this.occurredAt,
    required this.fingerprint,
  });

  final String type;
  final int amountCents;
  final String categoryId;
  final String note;
  final String channelLabel;
  final DateTime occurredAt;
  final String fingerprint;
}

/// Pure local Chinese payment notification parser (WeChat Pay, Alipay, UnionPay,
/// major Chinese bank apps, and bank SMS alerts). Zero network calls.
class PaymentNotificationParser {
  const PaymentNotificationParser._();

  static const Set<String> smsPackages = {
    'com.android.mms',
    'com.google.android.apps.messaging',
    'com.samsung.android.messaging',
    'com.miui.sms',
    'com.huawei.message',
    'com.hihonor.mms',
    'com.coloros.mms',
    'com.oplus.mms',
    'com.vivo.mms',
    'com.oneplus.mms',
  };

  static const Map<String, String> knownPaymentPackages = {
    'com.tencent.mm': '微信支付',
    'com.eg.android.AlipayGphone': '支付宝',
    'com.unionpay': '云闪付',
    'com.sankuai.meituan': '美团',
    'com.jingdong.app.mall': '京东',
    'com.xunmeng.pinduoduo': '拼多多',
    'com.cmbchina.pb': '招商银行',
    'com.icbc': '工商银行',
    'com.chinamworld.main': '建设银行',
    'com.android.bankabc': '农业银行',
    'com.chinamworld.bocmbci': '中国银行',
    'com.bankcomm.Bankcomm': '交通银行',
    'com.pingan.paces.ccms': '平安银行',
    'com.ecitic.bank.mobile': '中信银行',
    'com.spdbccc.app': '浦发银行',
    'com.cib.cibmb': '兴业银行',
    'com.cebbank.mobile.cemb': '光大银行',
    'com.yitong.mbank.psbc': '邮储银行',
    'com.cmbc.cc.mbank': '民生银行',
  };

  static final _rejectNoiseRe = RegExp(
    r'验证码|动态码|校验码|登录密码|优惠券|满减|最高立减|点击领取|立省|还款提醒|账单已出|待支付|待付款|即将到期|余额不足|扣款失败|交易失败|支付失败|已取消|已撤销|好友请求|点赞了',
  );

  static final _neutralTransferRe = RegExp(
    r'提现|转入余额宝|转出余额宝|余额宝收益|零钱通|零钱充值|充值零钱|信用卡还款|自动还款|基金申购|基金赎回|理财买入',
  );

  static final _wechatOfficialRe = RegExp(
    r'微信支付|微信收款助手|微信支付凭证|付款金额|已支付|收款到账|微信零钱|已收款|扣款凭证|服务通知',
  );

  static final _bankSmsMarkerRe = RegExp(
    r'银行|招行|工行|建行|农行|中行|交行|浦发|中信|兴业|平安|光大|广发|民生|邮储|尾号\d{4}|储蓄卡|信用卡|借记卡|一卡通',
  );

  static final _expenseKeywordRe = RegExp(
    r'付款|已支付|支付成功|实付|消费|支出|扣款|扣费|花呗|代扣|转出|买单',
  );

  static final _incomeKeywordRe = RegExp(
    r'收款|已收款|到账|入账|转入|发来.*红包|存入|工资',
  );

  static final _refundRe = RegExp(r'退款|退回|撤单');

  /// Strip balance / credit-limit / card-number / date fragments before amount extraction
  /// so account balances or card digits are never mistaken for transaction amounts.
  static final _stripBalanceRe = RegExp(
    r'(?:当前)?(?:活期)?(?:账户)?(?:可用)?(?:余额|可用额度|剩余额度|剩余|额度)[：:\s]*(?:人民币|RMB|CNY|¥|￥)?\s*[\d,]+(?:\.\d{1,2})?\s*元?',
    caseSensitive: false,
  );
  static final _stripCardTailRe = RegExp(r'尾号\s*\d{3,6}');
  static final _stripDateTimeRe = RegExp(
    r'\d{1,4}[年/\-]\d{1,2}[月/\-]\d{1,2}日?|\d{1,2}月\d{1,2}日|\d{1,2}:\d{2}(?::\d{2})?',
  );

  static final List<RegExp> _targetedAmountRegexes = [
    // Explicit labeled amount: 付款金额28.50元 / 消费人民币45.00元 / 支出¥19.9
    RegExp(
      r'(?:付款金额|支付金额|消费金额|扣款金额|实付|已支付|已付款|付款|消费|支出|扣款|扣费|收款|到账|入账|转入|转出)\s*(?:人民币|RMB|CNY|¥|￥)?\s*([0-9][0-9,]*(?:\.\d{1,2})?)\s*元?',
      caseSensitive: false,
    ),
    // Currency prefix: ¥18.50 / ￥28 / RMB 35.00
    RegExp(
      r'(?:¥|￥|RMB|CNY|人民币)\s*([0-9][0-9,]*(?:\.\d{1,2})?)',
      caseSensitive: false,
    ),
    // Trailing 元: 18.50元 / 一笔28.50元的支出
    RegExp(r'([0-9][0-9,]*(?:\.\d{1,2})?)\s*元'),
  ];

  static ParsedPaymentNotification? parse(RawCapturedNotification raw) {
    final pkg = raw.packageName.trim();
    if (pkg.isEmpty || pkg == 'com.worthly.worthly') return null;

    final title = raw.title.trim();
    final text = raw.text.trim();
    final combined = '$title $text'.trim();
    if (combined.isEmpty) return null;

    if (_rejectNoiseRe.hasMatch(combined)) return null;
    if (_neutralTransferRe.hasMatch(combined)) return null;
    if (_refundRe.hasMatch(combined)) return null;

    // Package-specific gate to prevent false positives on chats & generic SMS
    final isWechat = pkg == 'com.tencent.mm';
    final isSms = smsPackages.contains(pkg);
    final isKnownPayment = knownPaymentPackages.containsKey(pkg);

    if (isWechat) {
      if (!_wechatOfficialRe.hasMatch(combined)) return null;
    } else if (isSms) {
      if (!_bankSmsMarkerRe.hasMatch(combined)) return null;
    } else if (!isKnownPayment) {
      // Allow unlisted regional bank apps ONLY when they look unmistakably like bank alerts
      if (!_bankSmsMarkerRe.hasMatch(combined)) return null;
    }

    // Determine direction (expense vs income)
    final hasExpense = _expenseKeywordRe.hasMatch(combined);
    final hasIncome = _incomeKeywordRe.hasMatch(combined);
    if (!hasExpense && !hasIncome) return null;
    // Prefer expense when both appear in phrasing like "微信支付收款方..." vs "收款到账"
    final String type;
    if (hasExpense && !hasIncome) {
      type = 'expense';
    } else if (hasIncome && !hasExpense) {
      type = 'income';
    } else {
      // Disambiguate "收款方：" (expense) vs "微信支付收款100元" (income)
      if (RegExp(r'收款方|付款|消费|支出|扣款|实付').hasMatch(combined)) {
        type = 'expense';
      } else {
        type = 'income';
      }
    }

    // Extract transaction amount safely after stripping balances, card tails, and dates
    final cleanedForAmount = combined
        .replaceAll(_stripBalanceRe, ' ')
        .replaceAll(_stripCardTailRe, ' ')
        .replaceAll(_stripDateTimeRe, ' ');

    final amountCents = _extractAmountCents(cleanedForAmount);
    if (amountCents == null || amountCents <= 0) return null;
    // Guard against absurd misparsed IDs (> ¥10,000,000)
    if (amountCents > 1000000000) return null;

    final channelLabel = _resolveChannelLabel(pkg, combined);
    final merchant = _extractMerchant(text, title);
    final note = merchant.isNotEmpty ? merchant : channelLabel;
    final categoryId = inferCategoryId(
      type: type,
      merchantOrNote: '$note $combined',
    );
    final occurredAt = DateTime.fromMillisecondsSinceEpoch(raw.postedAtMs);
    final minuteBucket = raw.postedAtMs ~/ 60000;
    final fpSource =
        'auto_notif|$type|$amountCents|$minuteBucket|${note.toLowerCase()}';
    final fingerprint = sha256.convert(utf8.encode(fpSource)).toString();

    return ParsedPaymentNotification(
      type: type,
      amountCents: amountCents,
      categoryId: categoryId,
      note: note,
      channelLabel: channelLabel,
      occurredAt: occurredAt,
      fingerprint: fingerprint,
    );
  }

  static int? _extractAmountCents(String cleaned) {
    for (final re in _targetedAmountRegexes) {
      final match = re.firstMatch(cleaned);
      if (match != null) {
        final rawNum = match.group(1)?.replaceAll(',', '');
        if (rawNum == null) continue;
        final val = double.tryParse(rawNum);
        if (val != null && val > 0) {
          return (val * 100).round();
        }
      }
    }
    return null;
  }

  static String _resolveChannelLabel(String pkg, String combined) {
    if (knownPaymentPackages.containsKey(pkg)) {
      return knownPaymentPackages[pkg]!;
    }
    final bankMatch = RegExp(r'【([^】]{2,10})】').firstMatch(combined);
    if (bankMatch != null) return bankMatch.group(1)!.trim();
    if (combined.contains('招商') || combined.contains('招行')) return '招商银行';
    if (combined.contains('工商') || combined.contains('工行')) return '工商银行';
    if (combined.contains('建设') || combined.contains('建行')) return '建设银行';
    if (combined.contains('农业') || combined.contains('农行')) return '农业银行';
    return '银行卡';
  }

  static String _extractMerchant(String text, String title) {
    final patterns = [
      RegExp(r'(?:收款方|商户名称|商户|交易商户|商家)[：:\s]*([^，。,；;\n（(]{1,22})'),
      RegExp(r'向([^付款支付转出，。,；;\n\s]{1,18}?)(?:付款|支付|转出)'),
      RegExp(r'在([^消费支付扣款，。,；;\n\s]{1,18}?)(?:消费|支付|扣款)'),
    ];
    for (final re in patterns) {
      final m = re.firstMatch(text) ?? re.firstMatch(title);
      if (m != null) {
        final candidate = m.group(1)!.trim();
        if (candidate.isNotEmpty &&
            !RegExp(r'^(?:微信|支付宝|人民币|RMB|本人|尾号)').hasMatch(candidate)) {
          return candidate;
        }
      }
    }
    return '';
  }

  static String inferCategoryId({
    required String type,
    required String merchantOrNote,
  }) {
    if (type == 'income') {
      if (RegExp(r'工资|薪资|发薪|代发').hasMatch(merchantOrNote)) {
        return 'i_salary';
      }
      if (RegExp(r'奖金|报销|分红').hasMatch(merchantOrNote)) {
        return 'i_bonus';
      }
      return 'i_other';
    }

    // Order matches CsvBillParser: supermarket/daily before generic "会员"
    if (RegExp(r'山姆|盒马|超市|便利店|罗森|全家|7-?11|沃尔玛|永辉|宜家|日用|菜市场')
        .hasMatch(merchantOrNote)) {
      return 'c_daily';
    }
    if (RegExp(r'咖啡|拿铁|美式|星巴克|瑞幸|喜茶|霸王茶姬|奈雪|蜜雪|奶茶|茶饮|零食|甜品')
        .hasMatch(merchantOrNote)) {
      return 'c_drink';
    }
    if (RegExp(r'外卖|美团|饿了么|麦当劳|肯德基|汉堡|食堂|面馆|牛肉面|早餐|午饭|晚饭|快餐|餐饮|米线|沙县')
        .hasMatch(merchantOrNote)) {
      return 'c_food';
    }
    if (RegExp(r'火锅|烧烤|自助|日料|烤肉|酒馆|聚餐|海底捞').hasMatch(merchantOrNote)) {
      return 'c_dining';
    }
    if (RegExp(r'滴滴|高德打车|打车|地铁|公交|铁路|12306|航空|机票|加油|停车|高速|单车|哈啰')
        .hasMatch(merchantOrNote)) {
      return 'c_transit';
    }
    if (RegExp(r'房租|物业|水费|电费|燃气|供暖').hasMatch(merchantOrNote)) {
      return 'c_housing';
    }
    if (RegExp(r'医院|药房|诊所|挂号|体检|牙科').hasMatch(merchantOrNote)) {
      return 'c_health';
    }
    if (RegExp(r'数码|苹果|Apple|小米之家|华为|键盘|耳机|相机').hasMatch(merchantOrNote)) {
      return 'c_tech';
    }
    if (RegExp(r'电影|猫眼|演出|门票|游戏|Steam|任天堂|健身|台球|KTV')
        .hasMatch(merchantOrNote)) {
      return 'c_fun';
    }
    if (RegExp(r'淘宝|天猫|京东|拼多多|抖音电商|得物|优衣库|网易严选|服饰')
        .hasMatch(merchantOrNote)) {
      return 'c_shop';
    }
    if (RegExp(r'话费|联通|移动|电信|会员|订阅|云盘|iCloud|爱奇艺|腾讯视频|网易云|QQ音乐|哔哩哔哩')
        .hasMatch(merchantOrNote)) {
      return 'c_comm';
    }
    return 'c_other';
  }
}
