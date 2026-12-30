import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

final _yuanFormatter = NumberFormat('#,##0', 'en_US');

/// Formats integer cents into a plain currency string, e.g. `¥1,299` or `¥18.50`.
String formatMoneyPlain(
  int cents, {
  String symbol = '¥',
  bool compact = true,
  String sign = '',
}) {
  final abs = cents.abs();
  final yuan = abs ~/ 100;
  final dec = abs % 100;
  final yuanStr = _yuanFormatter.format(yuan);
  if (compact && dec == 0) {
    return '$sign$symbol$yuanStr';
  }
  final decStr = dec.toString().padLeft(2, '0');
  return '$sign$symbol$yuanStr.$decStr';
}

/// Swiss tabular currency display with scaled-down dimmed currency symbol and decimals.
class MoneyText extends StatelessWidget {
  const MoneyText({
    super.key,
    required this.cents,
    this.fontSize = 14,
    this.fontWeight = FontWeight.w600,
    this.color,
    this.symbol = '¥',
    this.compact = false,
    this.sign = '',
    this.lineThrough = false,
  });

  final int cents;
  final double fontSize;
  final FontWeight fontWeight;
  final Color? color;
  final String symbol;
  final bool compact;
  final String sign;
  final bool lineThrough;

  @override
  Widget build(BuildContext context) {
    final abs = cents.abs();
    final yuan = abs ~/ 100;
    final dec = abs % 100;
    final yuanStr = _yuanFormatter.format(yuan);
    final decStr = dec.toString().padLeft(2, '0');
    final showDec = !(compact && dec == 0);

    final baseColor = color ?? Theme.of(context).colorScheme.onSurface;
    final dimmedColor = baseColor.withValues(alpha: 0.64);
    final decoration = lineThrough ? TextDecoration.lineThrough : null;

    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: baseColor,
          height: 1.05,
          letterSpacing: -0.3,
          decoration: decoration,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        children: [
          if (sign.isNotEmpty) TextSpan(text: sign),
          TextSpan(
            text: symbol,
            style: TextStyle(
              fontSize: fontSize * 0.65,
              fontWeight: FontWeight.w500,
              color: dimmedColor,
            ),
          ),
          TextSpan(text: yuanStr),
          if (showDec)
            TextSpan(
              text: '.$decStr',
              style: TextStyle(
                fontSize: fontSize * 0.65,
                fontWeight: FontWeight.w500,
                color: dimmedColor,
              ),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
