import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/domain/magnitude_scale_engine.dart';
import '../../core/haptics/magnitude_haptics.dart';
import '../../core/theme/worthly_colors.dart';
import '../../core/utils/category_icons.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_format.dart';
import '../../providers/app_providers.dart';
import 'deep_link_parser.dart';

/// Shows a 1-second pre-filled confirmation dialog triggered by a shortcut URL.
Future<void> showShortcutConfirmDialog(
  BuildContext context,
  QuickAddDeepLink link,
) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ShortcutConfirmDialog(link: link),
  );
}

/// Shows minimal shortcut configuration & instant test sheet from Settings.
Future<void> showShortcutGuideSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _ShortcutGuideSheet(),
  );
}

class _ShortcutConfirmDialog extends ConsumerStatefulWidget {
  const _ShortcutConfirmDialog({required this.link});

  final QuickAddDeepLink link;

  @override
  ConsumerState<_ShortcutConfirmDialog> createState() =>
      _ShortcutConfirmDialogState();
}

class _ShortcutConfirmDialogState
    extends ConsumerState<_ShortcutConfirmDialog> {
  late String _categoryId;
  late final TextEditingController _noteCtrl;

  @override
  void initState() {
    super.initState();
    _categoryId = widget.link.categoryId;
    _noteCtrl = TextEditingController(text: widget.link.note);
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final now = DateTime.now();
    final cats = ref.read(categoriesStreamProvider).value ?? [];
    final catName =
        cats.where((c) => c.id == _categoryId).map((c) => c.name).firstOrNull ??
            '';
    final note = _noteCtrl.text.trim();
    final prefs = ref.read(preferencesStreamProvider).value;

    await ref.read(databaseProvider).addTransaction(
          type: widget.link.type,
          amountCents: widget.link.amountCents,
          categoryId: _categoryId,
          occurredAt: now,
          note: note.isNotEmpty ? note : catName,
          source: 'shortcut',
          cycle: widget.link.cycle,
        );

    final tier = MagnitudeScaleEngine.computeSensoryTier(
      widget.link.amountCents,
      monthlyBudgetCents: prefs?.defaultMonthlyBudgetCents ?? 600000,
    );
    await MagnitudeHapticsService.instance.triggerCommit(
      tier,
      enabled: prefs?.hapticsEnabled ?? true,
    );
    ref.read(activeMonthProvider.notifier).setMonth(monthKeyOf(now));

    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已入账 ${formatMoneyPlain(widget.link.amountCents)}'),
        duration: const Duration(milliseconds: 1300),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final cats = (ref.watch(categoriesStreamProvider).value ?? [])
        .where((e) => e.type == widget.link.type)
        .toList();

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      backgroundColor: c.surface,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '快捷记账',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded,
                      size: 18, color: c.textSecondary),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: c.canvas,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MoneyText(
                    cents: widget.link.amountCents,
                    fontSize: 30,
                    color: widget.link.type == 'income'
                        ? c.worthwhile
                        : c.textPrimary,
                    sign: widget.link.type == 'income' ? '+' : '',
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _noteCtrl,
                    style: TextStyle(fontSize: 13, color: c.textPrimary),
                    decoration: InputDecoration(
                      hintText: '备注',
                      hintStyle: TextStyle(fontSize: 12, color: c.textTertiary),
                      filled: true,
                      fillColor: c.surface,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: cats.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (context, idx) {
                  final cat = cats[idx];
                  final selected = cat.id == _categoryId;
                  return InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => setState(() => _categoryId = cat.id),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      decoration: BoxDecoration(
                        color: selected ? c.brandSoft : c.surfaceSubtle,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            categoryIconData(cat.iconKey),
                            size: 13,
                            color: selected ? c.brand : c.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            cat.name,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: selected ? c.brand : c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _confirm,
              style: FilledButton.styleFrom(
                backgroundColor: c.brandStrong,
                foregroundColor: c.brandFg,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                '确认入账',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShortcutGuideSheet extends StatelessWidget {
  const _ShortcutGuideSheet();

  static const _template =
      'worthly://quick-add?amount=金额&merchant=商户';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '快捷指令',
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded,
                    size: 18, color: c.textSecondary),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.canvas,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '支持在系统快捷指令、轻点背面或桌面小组件中通过以下链接直达记账：',
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _template,
                    style: TextStyle(
                      fontSize: 12,
                      color: c.brand,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () async {
                    await Clipboard.setData(const ClipboardData(text: _template));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('已复制链接模板'),
                        duration: Duration(milliseconds: 1200),
                      ),
                    );
                  },
                  style: TextButton.styleFrom(
                    backgroundColor: c.surfaceSubtle,
                    foregroundColor: c.textPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('复制模板', style: TextStyle(fontSize: 13)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    final parsed = DeepLinkParser.parse(
                      Uri.parse(DeepLinkParser.sampleQuickAddUrl),
                    );
                    Navigator.of(context).pop();
                    if (parsed is QuickAddDeepLink) {
                      showShortcutConfirmDialog(context, parsed);
                    }
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: c.brandStrong,
                    foregroundColor: c.brandFg,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '模拟唤起',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
