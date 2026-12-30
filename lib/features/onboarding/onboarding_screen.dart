import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/theme/worthly_colors.dart';
import '../../core/utils/money_format.dart';
import '../../providers/app_providers.dart';

/// Minimal 2-step cold-start onboarding (< 20s, fully skippable, zero preaching).
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _step = 0; // 0 = budget, 1 = wishes
  final _budgetCtrl = TextEditingController(text: '6000');
  final Set<int> _selectedTemplateIndices = {0};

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

  Future<void> _finish({bool skipWishes = false}) async {
    final db = ref.read(databaseProvider);
    final raw = _budgetCtrl.text.trim();
    final budgetYuan = double.tryParse(raw);
    final budgetCents =
        (budgetYuan != null && budgetYuan > 0) ? (budgetYuan * 100).round() : 0;

    if (!skipWishes && _selectedTemplateIndices.isNotEmpty) {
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
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    const quickBudgets = [3000, 6000, 10000, 15000];

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Worthly · ${_step + 1} / 2',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                      color: c.brand,
                    ),
                  ),
                  TextButton(
                    onPressed: () => _finish(skipWishes: true),
                    child: Text(
                      '跳过',
                      style: TextStyle(fontSize: 13, color: c.textTertiary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              if (_step == 0) ...[
                Text(
                  '设置月度预算',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '随时可改，也可以暂不设置',
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
                const SizedBox(height: 28),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text('¥',
                          style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w500,
                              color: c.textSecondary)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _budgetCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          decoration: InputDecoration(
                            hintText: '输入金额',
                            hintStyle: TextStyle(
                                fontSize: 18, color: c.textTertiary),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: quickBudgets.map((yuan) {
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                            right: yuan == quickBudgets.last ? 0 : 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(() => _budgetCtrl.text = '$yuan'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: c.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: c.border),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              formatMoneyPlain(yuan * 100),
                              style: TextStyle(
                                fontSize: 12.5,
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
                const Spacer(),
                Row(
                  children: [
                    TextButton(
                      onPressed: () {
                        _budgetCtrl.clear();
                        setState(() => _step = 1);
                      },
                      style: TextButton.styleFrom(
                        backgroundColor: c.surfaceSubtle,
                        foregroundColor: c.textSecondary,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('暂不设置', style: TextStyle(fontSize: 13)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => setState(() => _step = 1),
                        style: FilledButton.styleFrom(
                          backgroundColor: c.brandStrong,
                          foregroundColor: c.brandFg,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('下一步',
                            style: TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ],
                ),
              ] else ...[
                Text(
                  '选 1~2 个想买的心愿',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '用于月度统计里的等值对照，后续可随时增删改价',
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
                const SizedBox(height: 22),
                Expanded(
                  child: ListView.separated(
                    itemCount: _templates.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, idx) {
                      final tpl = _templates[idx];
                      final selected = _selectedTemplateIndices.contains(idx);
                      return InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          setState(() {
                            if (!selected) {
                              _selectedTemplateIndices.add(idx);
                            } else {
                              _selectedTemplateIndices.remove(idx);
                            }
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 14),
                          decoration: BoxDecoration(
                            color: selected ? c.brandSoft : c.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: selected ? c.brand : c.border,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                tpl.title,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: selected ? c.brand : c.textPrimary,
                                ),
                              ),
                              Text(
                                formatMoneyPlain(tpl.priceCents),
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: selected ? c.brand : c.textSecondary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ],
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
                Row(
                  children: [
                    TextButton(
                      onPressed: () => setState(() => _step = 0),
                      style: TextButton.styleFrom(
                        backgroundColor: c.surfaceSubtle,
                        foregroundColor: c.textSecondary,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('上一步', style: TextStyle(fontSize: 13)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _finish(skipWishes: false),
                        style: FilledButton.styleFrom(
                          backgroundColor: c.brandStrong,
                          foregroundColor: c.brandFg,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('开始使用',
                            style: TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
