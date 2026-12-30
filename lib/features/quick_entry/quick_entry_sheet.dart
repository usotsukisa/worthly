import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/domain/magnitude_scale_engine.dart';
import '../../core/domain/quick_expression_parser.dart';
import '../../core/haptics/magnitude_haptics.dart';
import '../../core/theme/worthly_colors.dart';
import '../../core/utils/category_icons.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_format.dart';
import '../../providers/app_providers.dart';

Future<void> showQuickEntrySheet(
  BuildContext context, {
  bool initialAiMode = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _QuickEntrySheet(initialAiMode: initialAiMode),
  );
}

class _QuickEntrySheet extends ConsumerStatefulWidget {
  const _QuickEntrySheet({this.initialAiMode = false});

  final bool initialAiMode;

  @override
  ConsumerState<_QuickEntrySheet> createState() => _QuickEntrySheetState();
}

class _QuickEntrySheetState extends ConsumerState<_QuickEntrySheet> {
  late bool _aiMode;
  String _txType = 'expense'; // expense | income
  String _expr = '';
  late String _categoryId;
  int _dateOffsetDays = 0; // 0 today, 1 yesterday, 2 day before
  DateTime? _customDate;
  String _cycle = 'once'; // once | monthly | yearly
  int _lastTierLevel = 1;

  final _noteController = TextEditingController();
  final _aiController = TextEditingController();
  List<ParsedExpenseDraft> _drafts = const [];

  @override
  void initState() {
    super.initState();
    _aiMode = widget.initialAiMode;
    _categoryId = smartDefaultExpenseCategoryId(DateTime.now());
  }

  @override
  void dispose() {
    _noteController.dispose();
    _aiController.dispose();
    super.dispose();
  }

  DateTime get _targetDate {
    if (_customDate != null) return _customDate!;
    return DateTime.now().subtract(Duration(days: _dateOffsetDays));
  }

  Future<void> _pickCustomDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _targetDate,
      firstDate: DateTime(2018, 1, 1),
      lastDate: now.add(const Duration(days: 1)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _customDate = DateTime(
        picked.year,
        picked.month,
        picked.day,
        now.hour,
        now.minute,
      );
    });
  }

  void _cycleOrPickDate() {
    if (_customDate != null) {
      setState(() {
        _customDate = null;
        _dateOffsetDays = 0;
      });
      return;
    }
    if (_dateOffsetDays < 2) {
      setState(() => _dateOffsetDays++);
    } else {
      _pickCustomDate();
    }
  }

  String _formatDatePillLabel() {
    if (_customDate != null) {
      final now = DateTime.now();
      if (_customDate!.year != now.year) {
        return '${_customDate!.year}/${_customDate!.month}/${_customDate!.day}';
      }
      return '${_customDate!.month}月${_customDate!.day}日';
    }
    const labels = ['今天', '昨天', '前天'];
    return labels[_dateOffsetDays];
  }

  int get _monthlyBudgetCents =>
      ref.read(preferencesStreamProvider).value?.defaultMonthlyBudgetCents ?? 0;

  bool get _hapticsEnabled =>
      ref.read(preferencesStreamProvider).value?.hapticsEnabled ?? true;

  void _onKey(String key) {
    MagnitudeHapticsService.instance.triggerKeyTap(enabled: _hapticsEnabled);

    if (key == 'back') {
      if (_expr.isNotEmpty) {
        setState(() => _expr = _expr.substring(0, _expr.length - 1));
      }
      return;
    }
    if (key == '+' || key == '-') {
      if (_expr.isEmpty || _expr.endsWith('+') || _expr.endsWith('-')) return;
      setState(() => _expr += key);
      return;
    }
    final seg = _expr.split(RegExp(r'[+\-]')).last;
    if (key == '.') {
      if (seg.contains('.')) return;
      setState(() => _expr += seg.isEmpty ? '0.' : '.');
      return;
    }
    if (seg.contains('.') && seg.split('.').last.length >= 2) return;
    if (seg.replaceAll('.', '').length >= 7) return;

    setState(() => _expr += key);

    final cents = QuickExpressionParser.evalExprToCents(_expr);
    if (cents > 0) {
      final tier = MagnitudeScaleEngine.computeSensoryTier(
        cents,
        monthlyBudgetCents: _monthlyBudgetCents,
      );
      if (tier.level > _lastTierLevel) {
        MagnitudeHapticsService.instance.triggerTierCross(
          tier,
          enabled: _hapticsEnabled,
        );
      }
      _lastTierLevel = tier.level;
    }
  }

  Future<void> _commitManual({required bool keepOpen}) async {
    final cents = QuickExpressionParser.evalExprToCents(_expr);
    if (cents <= 0) return;

    final occurredAt = _targetDate;
    final categories = ref.read(categoriesStreamProvider).value ?? [];
    final catName = categories
            .where((c) => c.id == _categoryId)
            .map((c) => c.name)
            .firstOrNull ??
        '';
    final note = _noteController.text.trim();

    await ref.read(databaseProvider).addTransaction(
          type: _txType,
          amountCents: cents,
          categoryId: _categoryId,
          occurredAt: occurredAt,
          note: note.isNotEmpty ? note : catName,
          cycle: _txType == 'expense' ? _cycle : 'once',
        );

    final tier = MagnitudeScaleEngine.computeSensoryTier(
      cents,
      monthlyBudgetCents: _monthlyBudgetCents,
    );
    await MagnitudeHapticsService.instance.triggerCommit(
      tier,
      enabled: _hapticsEnabled,
    );
    ref.read(activeMonthProvider.notifier).setMonth(monthKeyOf(occurredAt));

    if (!mounted) return;
    final msg = (_txType == 'expense' && _cycle != 'once') ? '已入账并设为定期' : '已入账';

    if (keepOpen) {
      setState(() {
        _expr = '';
        _cycle = 'once';
        _lastTierLevel = 1;
        _noteController.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(milliseconds: 1100),
        ),
      );
    } else {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(milliseconds: 1300),
        ),
      );
    }
  }

  Future<void> _commitAiDrafts() async {
    if (_drafts.isEmpty) return;
    final db = ref.read(databaseProvider);
    for (final d in _drafts) {
      await db.addTransaction(
        type: 'expense',
        amountCents: d.amountCents,
        categoryId: d.categoryId,
        occurredAt: d.occurredAt,
        note: d.note,
        source: 'voice_ai',
        cycle: d.cycle,
      );
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已记账 ${_drafts.length} 笔'),
        duration: const Duration(milliseconds: 1300),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final categories = ref.watch(categoriesStreamProvider).value ?? [];
    final prefs = ref.watch(preferencesStreamProvider).value;
    final budgetCents = prefs?.defaultMonthlyBudgetCents ?? 0;

    final filteredCats = categories.where((e) => e.type == _txType).toList();
    if (filteredCats.isNotEmpty &&
        !filteredCats.any((e) => e.id == _categoryId)) {
      _categoryId = filteredCats.first.id;
    }

    final cents = QuickExpressionParser.evalExprToCents(_expr);
    final tier = MagnitudeScaleEngine.computeSensoryTier(
      cents,
      monthlyBudgetCents: budgetCents,
    );
    final scale = MagnitudeScaleEngine.computeScale(
      cents,
      monthlyBudgetCents: budgetCents,
    );

    final barColor = _txType == 'income'
        ? c.worthwhile
        : switch (tier.level) {
            4 => c.avoidable,
            3 => c.brandStrong,
            2 => c.brand,
            _ => c.normal,
          };

    final targetDate = _targetDate;
    final cycleLabel = switch (_cycle) {
      'monthly' => '每月 ${targetDate.day} 日',
      'yearly' => '每年 ${targetDate.month}/${targetDate.day}',
      _ => '单次',
    };

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 14,
        bottom: MediaQuery.of(context).viewInsets.bottom + 14,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Switch Row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: c.surfaceSubtle,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          _TopChip(
                            label: '支出',
                            active: !_aiMode && _txType == 'expense',
                            onTap: () => setState(() {
                              _aiMode = false;
                              _txType = 'expense';
                            }),
                          ),
                          _TopChip(
                            label: '收入',
                            active: !_aiMode && _txType == 'income',
                            onTap: () => setState(() {
                              _aiMode = false;
                              _txType = 'income';
                              _cycle = 'once';
                            }),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _aiMode = !_aiMode),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _aiMode ? c.brandStrong : c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '一句话',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: _aiMode ? c.brandFg : c.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _cycleOrPickDate,
                      onLongPress: _pickCustomDate,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _customDate != null
                              ? c.brandSoft
                              : c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _formatDatePillLabel(),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: _customDate != null
                                ? c.brand
                                : c.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded,
                          size: 18, color: c.textSecondary),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (!_aiMode) ...[
              // Live Amount + Silent Scale Line
              SizedBox(
                height: 52,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 140),
                      style: TextStyle(
                        fontSize: tier.fontSize,
                        fontWeight: FontWeight.values[
                            ((tier.fontWeightIndex ~/ 100) - 1).clamp(0, 8)],
                        color:
                            _txType == 'income' ? c.worthwhile : c.textPrimary,
                      ),
                      child: MoneyText(
                        cents: cents,
                        fontSize: tier.fontSize,
                        fontWeight: FontWeight.values[
                            ((tier.fontWeightIndex ~/ 100) - 1).clamp(0, 8)],
                        color:
                            _txType == 'income' ? c.worthwhile : c.textPrimary,
                        compact: true,
                      ),
                    ),
                    if (_expr.contains('+') || _expr.contains('-'))
                      Text(
                        _expr,
                        style: TextStyle(
                          fontSize: 12,
                          color: c.textTertiary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  height: 3,
                  color: c.surfaceSubtle,
                  alignment: Alignment.centerLeft,
                  child: AnimatedFractionallySizedBox(
                    duration: const Duration(milliseconds: 150),
                    widthFactor: cents > 0 ? scale.ratio : 0.04,
                    child: Container(color: barColor),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // 3x4 Category Grid
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: filteredCats.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  childAspectRatio: 1.55,
                ),
                itemBuilder: (context, idx) {
                  final cat = filteredCats[idx];
                  final selected = cat.id == _categoryId;
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _categoryId = cat.id),
                    child: Container(
                      decoration: BoxDecoration(
                        color: selected ? c.brandSoft : c.canvas,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            categoryIconData(cat.iconKey),
                            size: 16,
                            color: selected ? c.brand : c.textSecondary,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            cat.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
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
              const SizedBox(height: 10),

              // Note + 1-Tap Cycle Capsule (单次 / 每月 / 每年)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _noteController,
                      style: TextStyle(fontSize: 13, color: c.textPrimary),
                      decoration: InputDecoration(
                        hintText: '备注（可选）',
                        hintStyle:
                            TextStyle(fontSize: 12.5, color: c.textTertiary),
                        filled: true,
                        fillColor: c.surfaceSubtle,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  if (_txType == 'expense') ...[
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        const order = ['once', 'monthly', 'yearly'];
                        setState(() {
                          _cycle = order[(order.indexOf(_cycle) + 1) % 3];
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 10),
                        decoration: BoxDecoration(
                          color: _cycle == 'once'
                              ? c.surfaceSubtle
                              : c.brandSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          cycleLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: _cycle == 'once' ? c.textSecondary : c.brand,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),

              // 4x4 Keypad
              _KeypadGrid(
                onKey: _onKey,
                onSaveNext: () => _commitManual(keepOpen: true),
                onSaveDone: () => _commitManual(keepOpen: false),
              ),
            ] else ...[
              // Natural Language One-Sentence Mode
              TextField(
                controller: _aiController,
                maxLines: 3,
                style: TextStyle(fontSize: 14, color: c.textPrimary),
                decoration: InputDecoration(
                  hintText: '例如：早上拿铁 19，午饭牛肉面 32，每月云盘会员 38',
                  hintStyle: TextStyle(fontSize: 13, color: c.textTertiary),
                  filled: true,
                  fillColor: c.surfaceSubtle,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () {
                      _aiController.text = '早上拿铁 19，午饭牛肉面 32，每月云盘会员 38';
                    },
                    style: TextButton.styleFrom(
                      backgroundColor: c.surfaceSubtle,
                      foregroundColor: c.textSecondary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('填入示例', style: TextStyle(fontSize: 12)),
                  ),
                  FilledButton(
                    onPressed: () {
                      setState(() {
                        _drafts = QuickExpressionParser.parseNaturalSentence(
                          _aiController.text,
                        );
                      });
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: c.brandStrong,
                      foregroundColor: c.brandFg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('识别草稿',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
              if (_drafts.isNotEmpty) ...[
                const SizedBox(height: 10),
                ..._drafts.map((d) {
                  final cat = categories
                      .where((e) => e.id == d.categoryId)
                      .firstOrNull;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: c.canvas,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${d.note} · ${cat?.name ?? ''}${d.cycle == 'monthly' ? ' · 每月' : ''}',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: c.textPrimary),
                          ),
                        ),
                        MoneyText(
                          cents: d.amountCents,
                          fontSize: 13.5,
                          compact: true,
                          color: c.textPrimary,
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _commitAiDrafts,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.brandStrong,
                    foregroundColor: c.brandFg,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    '全部记账 (${_drafts.length} 笔)',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _TopChip extends StatelessWidget {
  const _TopChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? c.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: active ? c.textPrimary : c.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _KeypadGrid extends StatelessWidget {
  const _KeypadGrid({
    required this.onKey,
    required this.onSaveNext,
    required this.onSaveDone,
  });

  final ValueChanged<String> onKey;
  final VoidCallback onSaveNext;
  final VoidCallback onSaveDone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    Widget keyBtn(
      String label,
      VoidCallback onTap, {
      Color? bg,
      Color? fg,
      double fontSize = 17,
      FontWeight weight = FontWeight.w500,
      IconData? icon,
    }) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            height: 46,
            decoration: BoxDecoration(
              color: bg ?? c.surfaceSubtle,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: icon != null
                ? Icon(icon, size: 19, color: fg ?? c.textSecondary)
                : Text(
                    label,
                    style: TextStyle(
                      fontSize: fontSize,
                      fontWeight: weight,
                      color: fg ?? c.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            keyBtn('1', () => onKey('1')),
            const SizedBox(width: 6),
            keyBtn('2', () => onKey('2')),
            const SizedBox(width: 6),
            keyBtn('3', () => onKey('3')),
            const SizedBox(width: 6),
            keyBtn('', () => onKey('back'), icon: Icons.backspace_outlined),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            keyBtn('4', () => onKey('4')),
            const SizedBox(width: 6),
            keyBtn('5', () => onKey('5')),
            const SizedBox(width: 6),
            keyBtn('6', () => onKey('6')),
            const SizedBox(width: 6),
            keyBtn('+', () => onKey('+'), fg: c.textSecondary),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            keyBtn('7', () => onKey('7')),
            const SizedBox(width: 6),
            keyBtn('8', () => onKey('8')),
            const SizedBox(width: 6),
            keyBtn('9', () => onKey('9')),
            const SizedBox(width: 6),
            keyBtn('−', () => onKey('-'), fg: c.textSecondary),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            keyBtn('.', () => onKey('.')),
            const SizedBox(width: 6),
            keyBtn('0', () => onKey('0')),
            const SizedBox(width: 6),
            keyBtn(
              '再记',
              onSaveNext,
              bg: c.brandSoft,
              fg: c.brand,
              fontSize: 13,
              weight: FontWeight.w600,
            ),
            const SizedBox(width: 6),
            keyBtn(
              '完成',
              onSaveDone,
              bg: c.brandStrong,
              fg: c.brandFg,
              fontSize: 13,
              weight: FontWeight.w600,
            ),
          ],
        ),
      ],
    );
  }
}
