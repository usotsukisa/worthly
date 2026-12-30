import 'package:material_ui/material_ui.dart';

/// Minimalist monochrome icon mapping for Worthly's built-in categories.
IconData categoryIconData(String iconKey) {
  switch (iconKey) {
    case 'utensils':
      return Icons.restaurant_outlined;
    case 'cup':
      return Icons.local_cafe_outlined;
    case 'train':
      return Icons.directions_subway_outlined;
    case 'bag':
      return Icons.shopping_bag_outlined;
    case 'spark':
      return Icons.auto_awesome_outlined;
    case 'home':
      return Icons.home_outlined;
    case 'chip':
      return Icons.devices_outlined;
    case 'ticket':
      return Icons.confirmation_number_outlined;
    case 'building':
      return Icons.apartment_outlined;
    case 'heart':
      return Icons.favorite_border_rounded;
    case 'wifi':
      return Icons.subscriptions_outlined;
    case 'wallet':
      return Icons.account_balance_wallet_outlined;
    case 'star':
      return Icons.star_outline_rounded;
    default:
      return Icons.radio_button_unchecked_rounded;
  }
}

/// Time-of-day smart default expense category ID.
String smartDefaultExpenseCategoryId(DateTime now) {
  final h = now.hour;
  if ((h >= 7 && h <= 9) || (h >= 11 && h <= 13) || (h >= 17 && h <= 20)) {
    return 'c_food';
  }
  if (h >= 14 && h <= 16) {
    return 'c_drink';
  }
  return 'c_shop';
}

/// Neutral regret reason options (strictly zero preaching/pejorative labels).
const List<({String key, String label})> kRegretReasons = [
  (key: 'impulse', label: '冲动'),
  (key: 'bundle', label: '凑单'),
  (key: 'convenience', label: '便利溢价'),
  (key: 'unused', label: '闲置'),
];
