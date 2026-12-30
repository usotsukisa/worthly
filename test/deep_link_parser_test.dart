import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/features/shortcut/deep_link_parser.dart';

void main() {
  group('DeepLinkParser', () {
    test('parses quick-add URL with auto category detection', () {
      final link = DeepLinkParser.parse(
        Uri.parse(DeepLinkParser.sampleQuickAddUrl),
      );
      expect(link, isA<QuickAddDeepLink>());
      final add = link! as QuickAddDeepLink;
      expect(add.amountCents, 1850);
      expect(add.note, '瑞幸咖啡');
      expect(add.categoryId, 'c_drink');
      expect(add.type, 'expense');
      expect(add.cycle, 'once');
    });

    test('supports explicit category name, monthly cycle, and income type', () {
      final link = DeepLinkParser.parse(
        Uri.parse(
          'worthly://quick-add?amount=68&merchant=云盘&category=通讯订阅&cycle=monthly',
        ),
      );
      expect(link, isA<QuickAddDeepLink>());
      final add = link! as QuickAddDeepLink;
      expect(add.amountCents, 6800);
      expect(add.categoryId, 'c_comm');
      expect(add.cycle, 'monthly');
    });

    test('parses quick-entry and voice-entry widget links', () {
      final manual = DeepLinkParser.parse(Uri.parse('worthly://quick-entry'));
      final voice = DeepLinkParser.parse(Uri.parse('worthly://voice-entry'));
      expect((manual! as QuickEntryDeepLink).aiMode, isFalse);
      expect((voice! as QuickEntryDeepLink).aiMode, isTrue);
    });

    test('ignores non-worthly schemes and falls back when amount missing', () {
      expect(DeepLinkParser.parse(Uri.parse('https://example.com')), isNull);
      final missingAmt = DeepLinkParser.parse(Uri.parse('worthly://quick-add'));
      expect(missingAmt, isA<QuickEntryDeepLink>());
    });
  });
}
