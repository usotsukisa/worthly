import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/theme/worthly_colors.dart';
import '../../core/utils/money_format.dart';
import '../../providers/app_providers.dart';

enum _StartMode { blank, sample }

/// Calm, single-screen user initialization (< 10s, clean blank start by default,
/// monthly budget & wishes are strictly optional).
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  _StartMode _mode = _StartMode.blank;
  bool _showBudgetInput = false;
  bool _submitting = false;
  final _budgetCtrl = TextEditingController();
  final Set<int> _selectedTemplateIndices = {};

  static const _templates = [
    (title: 'Keychron 机械键盘', priceCents: 69900),
    (title: 'AirPods Pro 2', priceCents: 129900),
    (title: '人体工学椅', priceCents: 180000),
    (title: '掌上游戏机', priceCents: 210000),
    (title: '短途自由行', priceCents: 350000),
  ];

  @override
  void dispose() {
    _budgetCtrl.dispose();
    super.dispose();
  }

  int _parseOptionalBudgetCents() {
    final raw = _budgetCtrl.text.trim();
    if (raw.isEmpty) return 0;
    final budgetYuan = double.tryParse(raw);
    if (budgetYuan == null || budgetYuan <= 0) return 0;
    return (budgetYuan * 100).round();
  }

  Future<void> _finish({bool skipAll = false}) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final db = ref.read(databaseProvider);

      if (!skipAll && _mode == _StartMode.sample) {
        await db.seedSampleDataset();
        await db.syncDueRecurringTransactions();
        await db.updatePreferences(
          defaultMonthlyBudgetCents: 0,
          onboardingCompleted: true,
        );
        return;
      }

      final budgetCents = skipAll ? 0 : _parseOptionalBudgetCents();
      if (!skipAll && _selectedTemplateIndices.isNotEmpty) {
        final existing = await (db.select(db.wishlistItems)
              ..where((t) => t.deletedAt.isNull()))
            .get();
        final existingTitles =
            existing.map((e) => e.title.trim().toLowerCase()).toSet();
        var isFirst = existing.where((e) => e.status == 'active').isEmpty;
        for (final idx in _selectedTemplateIndices) {
          final tpl = _templates[idx];
          if (existingTitles.contains(tpl.title.toLowerCase())) continue;
          await db.addWishlistItem(
            title: tpl.title,
            priceCents: tpl.priceCents,
            isPrimary: isFirst,
          );
          isFirst = false;
        }
      }

      await db.updatePreferences(
        defaultMonthlyBudgetCents: budgetCents,
        onboardingCompleted: true,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    const quickBudgets = [3000, 6000, 10000, 15000];
    final parsedBudgetCents = _parseOptionalBudgetCents();

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Worthly · 衡值',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.5,
                          color: c.brand,
                        ),
                      ),
                      TextButton(
                        onPressed: _submitting ? null : () => _finish(skipAll: true),
                        child: Text(
                          '跳过',
                          style: TextStyle(fontSize: 13, color: c.textTertiary),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    '开始使用',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '选择起始方式，所有偏好之后均可随时修改或清空',
                    style: TextStyle(fontSize: 13, color: c.textSecondary),
                  ),
                  const SizedBox(height: 22),

                  // Mode Selector: Blank Ledger (default) vs Sample Demo
                  _StartModeCard(
                    title: '空白账本开始',
                    subtitle: '干净起步，无示例数据，直接记录自己的真实账单',
                    selected: _mode == _StartMode.blank,
                    onTap: () => setState(() => _mode = _StartMode.blank),
                  ),
                  const SizedBox(height: 10),
                  _StartModeCard(
                    title: '载入体验示例',
                    subtitle: '先看一组示例账单、比例尺与心愿对照，熟悉后可一键清空',
                    selected: _mode == _StartMode.sample,
                    onTap: () => setState(() => _mode = _StartMode.sample),
                  ),

                  // Strictly optional preferences for blank ledger start
                  if (_mode == _StartMode.blank) ...[
                    const SizedBox(height: 24),

                    // Optional Monthly Budget (collapsed by default)
                    Container(
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: c.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          InkWell(
                            onTap: () => setState(
                                () => _showBudgetInput = !_showBudgetInput),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 14),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        '月度预算',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                          color: c.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: c.surfaceSubtle,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          '可选',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: c.textTertiary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    children: [
                                      Text(
                                        parsedBudgetCents > 0
                                            ? formatMoneyPlain(
                                                parsedBudgetCents)
                                            : '暂不设置',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: parsedBudgetCents > 0
                                              ? c.brand
                                              : c.textTertiary,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        _showBudgetInput
                                            ? Icons.expand_less_rounded
                                            : Icons.expand_more_rounded,
                                        size: 18,
                                        color: c.textTertiary,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_showBudgetInput) ...[
                            Divider(height: 1, color: c.border),
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 12, 16, 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: c.canvas,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.baseline,
                                      textBaseline: TextBaseline.alphabetic,
                                      children: [
                                        Text('¥',
                                            style: TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w500,
                                                color: c.textSecondary)),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: TextField(
                                            controller: _budgetCtrl,
                                            onChanged: (_) => setState(() {}),
                                            keyboardType: const TextInputType
                                                .numberWithOptions(
                                                decimal: true),
                                            style: TextStyle(
                                              fontSize: 22,
                                              fontWeight: FontWeight.w600,
                                              color: c.textPrimary,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures()
                                              ],
                                            ),
                                            decoration: InputDecoration(
                                              hintText: '留空即不设预算',
                                              hintStyle: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w400,
                                                color: c.textTertiary,
                                              ),
                                              border: InputBorder.none,
                                              isDense: true,
                                            ),
                                          ),
                                        ),
                                        if (_budgetCtrl.text.isNotEmpty)
                                          IconButton(
                                            onPressed: () => setState(
                                                () => _budgetCtrl.clear()),
                                            icon: Icon(Icons.close_rounded,
                                                size: 16,
                                                color: c.textTertiary),
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                              minWidth: 24,
                                              minHeight: 24,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: quickBudgets.map((yuan) {
                                      return Expanded(
                                        child: Padding(
                                          padding: EdgeInsets.only(
                                            right: yuan == quickBudgets.last
                                                ? 0
                                                : 6,
                                          ),
                                          child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            onTap: () => setState(() =>
                                                _budgetCtrl.text = '$yuan'),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 8),
                                              decoration: BoxDecoration(
                                                color: c.canvas,
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              alignment: Alignment.center,
                                              child: Text(
                                                formatMoneyPlain(yuan * 100),
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w500,
                                                  color: c.textSecondary,
                                                  fontFeatures: const [
                                                    FontFeature.tabularFigures()
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Optional Wishlist Quick Picks (none pre-selected)
                    Padding(
                      padding: const EdgeInsets.only(left: 2, bottom: 10),
                      child: Row(
                        children: [
                          Text(
                            '常用心愿',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '可选 · 用于统计里的等值对照',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var idx = 0; idx < _templates.length; idx++)
                          _WishPickChip(
                            title: _templates[idx].title,
                            priceCents: _templates[idx].priceCents,
                            selected: _selectedTemplateIndices.contains(idx),
                            onTap: () {
                              setState(() {
                                if (!_selectedTemplateIndices.remove(idx)) {
                                  _selectedTemplateIndices.add(idx);
                                }
                              });
                            },
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),

            // Sticky Bottom Action
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _submitting ? null : () => _finish(),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.brandStrong,
                    foregroundColor: c.brandFg,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    _mode == _StartMode.blank ? '开始记账' : '载入示例并体验',
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StartModeCard extends StatelessWidget {
  const _StartModeCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: selected ? c.brandSoft : c.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? c.brand : c.border,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              size: 20,
              color: selected ? c.brand : c.textTertiary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: selected ? c.brand : c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: c.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WishPickChip extends StatelessWidget {
  const _WishPickChip({
    required this.title,
    required this.priceCents,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final int priceCents;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? c.brandSoft : c.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? c.brand : c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? c.brand : c.textPrimary,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              formatMoneyPlain(priceCents),
              style: TextStyle(
                fontSize: 11.5,
                color: selected ? c.brand : c.textTertiary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
