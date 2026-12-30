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

/// Shows a 1-second pre-filled confirmation dialog triggered transparently
/// when an external system shortcut or widget opens a `worthly://` link.
Future<void> showShortcutConfirmDialog(
  BuildContext context,
  QuickAddDeepLink link,
) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ShortcutConfirmDialog(link: link),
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
    final messenger = ScaffoldMessenger.of(context);
    final occurredAt = widget.link.occurredAt ?? DateTime.now();
    final cats = ref.read(categoriesStreamProvider).value ?? [];
    final catName =
        cats.where((c) => c.id == _categoryId).map((c) => c.name).firstOrNull ??
            '';
    final note = _noteCtrl.text.trim();
    final resolvedNote = note.isNotEmpty ? note : catName;
    final prefs = ref.read(preferencesStreamProvider).value;
    final db = ref.read(databaseProvider);

    if (widget.link.source == 'auto_notification' &&
        widget.link.externalFingerprint != null) {
      await db.addAutoRecordedTransaction(
        type: widget.link.type,
        amountCents: widget.link.amountCents,
        categoryId: _categoryId,
        occurredAt: occurredAt,
        note: resolvedNote,
        externalFingerprint: widget.link.externalFingerprint!,
      );
    } else {
      await db.addTransaction(
        type: widget.link.type,
        amountCents: widget.link.amountCents,
        categoryId: _categoryId,
        occurredAt: occurredAt,
        note: resolvedNote,
        source: widget.link.source,
        cycle: widget.link.cycle,
        externalFingerprint: widget.link.externalFingerprint,
      );
    }

    final tier = MagnitudeScaleEngine.computeSensoryTier(
      widget.link.amountCents,
      monthlyBudgetCents: prefs?.defaultMonthlyBudgetCents ?? 0,
    );
    MagnitudeHapticsService.instance.triggerCommit(
      tier,
      enabled: prefs?.hapticsEnabled ?? true,
    );
    ref.read(activeMonthProvider.notifier).setMonth(monthKeyOf(occurredAt));

    if (!mounted) return;
    Navigator.of(context).pop();
    messenger.showSnackBar(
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

