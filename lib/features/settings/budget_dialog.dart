import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/worthly_colors.dart';
import '../../core/utils/money_format.dart';
import '../../providers/app_providers.dart';

/// Shows the custom monthly budget dialog (arbitrary input + quick-fill chips + unset).
Future<void> showCustomBudgetDialog(
  BuildContext context,
  WidgetRef ref, {
  required int currentBudgetCents,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _CustomBudgetDialog(currentBudgetCents: currentBudgetCents),
  );
}

class _CustomBudgetDialog extends ConsumerStatefulWidget {
  const _CustomBudgetDialog({required this.currentBudgetCents});

  final int currentBudgetCents;

  @override
  ConsumerState<_CustomBudgetDialog> createState() =>
      _CustomBudgetDialogState();
}

class _CustomBudgetDialogState extends ConsumerState<_CustomBudgetDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    final initial = widget.currentBudgetCents > 0
        ? (widget.currentBudgetCents % 100 == 0
            ? '${widget.currentBudgetCents ~/ 100}'
            : (widget.currentBudgetCents / 100).toStringAsFixed(2))
        : '';
    _controller = TextEditingController(text: initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save(int cents) async {
    await ref
        .read(databaseProvider)
        .updatePreferences(defaultMonthlyBudgetCents: cents);
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          cents > 0 ? '已设为 ${formatMoneyPlain(cents)}' : '已关闭月度预算',
        ),
        duration: const Duration(milliseconds: 1400),
      ),
    );
  }

  Future<void> _submitInput() async {
    final raw = _controller.text.trim();
    if (raw.isEmpty) {
      await _save(0);
      return;
    }
    final value = double.tryParse(raw);
    if (value == null || value < 0) return;
    await _save((value * 100).round());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    const quickAmounts = [3000, 6000, 10000, 15000];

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
                  '月度预算',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, size: 18, color: c.textSecondary),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: c.surfaceSubtle,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '¥',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      decoration: InputDecoration(
                        hintText: '输入自定义金额',
                        hintStyle: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w400,
                          color: c.textTertiary,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                      onSubmitted: (_) => _submitInput(),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: quickAmounts.map((yuan) {
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: yuan == quickAmounts.last ? 0 : 6,
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        _controller.text = '$yuan';
                        _controller.selection = TextSelection.fromPosition(
                          TextPosition(offset: _controller.text.length),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: c.canvas,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          formatMoneyPlain(yuan * 100),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: c.textSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                TextButton(
                  onPressed: () => _save(0),
                  style: TextButton.styleFrom(
                    backgroundColor: c.surfaceSubtle,
                    foregroundColor: c.textSecondary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('不设预算', style: TextStyle(fontSize: 13)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: _submitInput,
                    style: FilledButton.styleFrom(
                      backgroundColor: c.brandStrong,
                      foregroundColor: c.brandFg,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      '保存',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
