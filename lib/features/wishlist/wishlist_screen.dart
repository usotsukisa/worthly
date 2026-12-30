import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/database/app_database.dart';
import '../../core/theme/worthly_colors.dart';
import '../../core/utils/money_format.dart';
import '../../providers/app_providers.dart';

class WishlistScreen extends ConsumerStatefulWidget {
  const WishlistScreen({super.key});

  @override
  ConsumerState<WishlistScreen> createState() => _WishlistScreenState();
}

class _WishlistScreenState extends ConsumerState<WishlistScreen> {
  bool _showFulfilled = false;

  Future<void> _openAddWishDialog() async {
    final titleCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    var isPrimary = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final c = ctx.colors;
        return StatefulBuilder(
          builder: (ctx, setModalState) => Dialog(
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
                      Text('添加心愿',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary)),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: Icon(Icons.close_rounded,
                            size: 18, color: c.textSecondary),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    autofocus: true,
                    decoration: _inputDeco(c, '物品或体验名称'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: _inputDeco(c, '参考价格（元）'),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    value: isPrimary,
                    onChanged: (v) => setModalState(() => isPrimary = v ?? false),
                    title: Text('设为主要心愿',
                        style: TextStyle(fontSize: 13, color: c.textSecondary)),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    dense: true,
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: () async {
                      final title = titleCtrl.text.trim();
                      final price = double.tryParse(priceCtrl.text.trim());
                      if (title.isEmpty || price == null || price <= 0) return;
                      await ref.read(databaseProvider).addWishlistItem(
                            title: title,
                            priceCents: (price * 100).round(),
                            isPrimary: isPrimary,
                          );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: c.brandStrong,
                      foregroundColor: c.brandFg,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('添加',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    titleCtrl.dispose();
    priceCtrl.dispose();
  }

  Future<void> _openFulfillDialog(WishlistItemRow wish) async {
    final priceCtrl = TextEditingController(
      text: (wish.priceCents % 100 == 0
          ? '${wish.priceCents ~/ 100}'
          : (wish.priceCents / 100).toStringAsFixed(2)),
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final c = ctx.colors;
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
                    Text('确认已购入',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary)),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: Icon(Icons.close_rounded,
                          size: 18, color: c.textSecondary),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(wish.title,
                    style: TextStyle(fontSize: 13.5, color: c.textSecondary)),
                const SizedBox(height: 12),
                TextField(
                  controller: priceCtrl,
                  autofocus: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: _inputDeco(c, '实付金额（元）'),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () async {
                    final paid = double.tryParse(priceCtrl.text.trim());
                    if (paid == null || paid <= 0) return;
                    await ref.read(databaseProvider).fulfillWishlistItem(
                          wishId: wish.id,
                          actualPaidCents: (paid * 100).round(),
                        );
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    setState(() => _showFulfilled = true);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: c.brandStrong,
                    foregroundColor: c.brandFg,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('记入账单',
                      style: TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
        );
      },
    );
    priceCtrl.dispose();
  }

  Future<void> _openEditWishDialog(WishlistItemRow wish) async {
    final titleCtrl = TextEditingController(text: wish.title);
    final priceCtrl = TextEditingController(
      text: wish.priceCents % 100 == 0
          ? '${wish.priceCents ~/ 100}'
          : (wish.priceCents / 100).toStringAsFixed(2),
    );
    var isPrimary = wish.isPrimary;
    final isActive = wish.status == 'active';

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final c = ctx.colors;
        return StatefulBuilder(
          builder: (ctx, setModalState) => Dialog(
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
                      Text('编辑心愿',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary)),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: Icon(Icons.close_rounded,
                            size: 18, color: c.textSecondary),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    decoration: _inputDeco(c, '物品或体验名称'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: _inputDeco(c, '参考价格（元）'),
                  ),
                  if (isActive) ...[
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      value: isPrimary,
                      onChanged: (v) =>
                          setModalState(() => isPrimary = v ?? false),
                      title: Text('设为主要心愿',
                          style:
                              TextStyle(fontSize: 13, color: c.textSecondary)),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      dense: true,
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () async {
                          await ref
                              .read(databaseProvider)
                              .softDeleteWishlistItem(wish.id);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                        style: TextButton.styleFrom(
                          backgroundColor: c.surfaceSubtle,
                          foregroundColor: c.avoidable,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('删除', style: TextStyle(fontSize: 13)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: () async {
                            final title = titleCtrl.text.trim();
                            final price = double.tryParse(priceCtrl.text.trim());
                            if (title.isEmpty || price == null || price <= 0) {
                              return;
                            }
                            await ref.read(databaseProvider).updateWishlistItem(
                                  wishId: wish.id,
                                  title: title,
                                  priceCents: (price * 100).round(),
                                  isPrimary: isActive ? isPrimary : null,
                                );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: c.brandStrong,
                            foregroundColor: c.brandFg,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('保存',
                              style: TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    titleCtrl.dispose();
    priceCtrl.dispose();
  }

  InputDecoration _inputDeco(WorthlyColors c, String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 13, color: c.textTertiary),
      filled: true,
      fillColor: c.surfaceSubtle,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final wishes = ref.watch(wishlistStreamProvider).value ?? [];
    final txs = ref.watch(transactionsStreamProvider).value ?? [];
    final db = ref.read(databaseProvider);

    final activeWishes = wishes.where((w) => w.status == 'active').toList();
    final fulfilledWishes =
        wishes.where((w) => w.status == 'fulfilled').toList();
    final shown = _showFulfilled ? fulfilledWishes : activeWishes;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 108),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: c.surfaceSubtle,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  _TabPill(
                    label: '心愿 ${activeWishes.length}',
                    active: !_showFulfilled,
                    onTap: () => setState(() => _showFulfilled = false),
                  ),
                  _TabPill(
                    label: '已购入 ${fulfilledWishes.length}',
                    active: _showFulfilled,
                    onTap: () => setState(() => _showFulfilled = true),
                  ),
                ],
              ),
            ),
            FilledButton(
              onPressed: _openAddWishDialog,
              style: FilledButton.styleFrom(
                backgroundColor: c.brandStrong,
                foregroundColor: c.brandFg,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                minimumSize: Size.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: const Text('+ 添加',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (shown.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 48),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.border),
            ),
            alignment: Alignment.center,
            child: Text('暂无条目',
                style: TextStyle(fontSize: 13, color: c.textTertiary)),
          )
        else
          ...shown.map((w) {
            if (w.status == 'active') {
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: c.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _openEditWishDialog(w),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    w.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                ),
                                if (w.isPrimary) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: c.brandSoft,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '主心愿',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w500,
                                        color: c.brand,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 5),
                            MoneyText(
                              cents: w.priceCents,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              compact: true,
                              color: c.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (!w.isPrimary)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: TextButton(
                          onPressed: () => db.setPrimaryWish(w.id),
                          style: TextButton.styleFrom(
                            backgroundColor: c.surfaceSubtle,
                            foregroundColor: c.textSecondary,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 7),
                            minimumSize: Size.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child:
                              const Text('设为主', style: TextStyle(fontSize: 11.5)),
                        ),
                      ),
                    TextButton(
                      onPressed: () => _openFulfillDialog(w),
                      style: TextButton.styleFrom(
                        backgroundColor: c.brandSoft,
                        foregroundColor: c.brand,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 7),
                        minimumSize: Size.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text('已购入',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              );
            }

            final linkedTx =
                txs.where((t) => t.wishlistItemId == w.id).firstOrNull;
            final txStatus = linkedTx?.valueStatus ?? 'normal';
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: c.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _openEditWishDialog(w),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            w.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          MoneyText(
                            cents: linkedTx?.amountCents ?? w.priceCents,
                            fontSize: 13.5,
                            compact: true,
                            color: c.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (linkedTx != null) ...[
                    _RatePill(
                      label: '值得',
                      active: txStatus == 'worthwhile',
                      activeColor: c.worthwhile,
                      onTap: () => db.setTransactionValueStatus(
                        linkedTx.id,
                        txStatus == 'worthwhile' ? 'normal' : 'worthwhile',
                      ),
                    ),
                    const SizedBox(width: 6),
                    _RatePill(
                      label: '不值',
                      active: txStatus == 'avoidable',
                      activeColor: c.avoidable,
                      onTap: () => db.setTransactionValueStatus(
                        linkedTx.id,
                        txStatus == 'avoidable' ? 'normal' : 'avoidable',
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
      ],
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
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
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? c.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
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

class _RatePill extends StatelessWidget {
  const _RatePill({
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? activeColor : c.surfaceSubtle,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: active ? Colors.white : c.textSecondary,
          ),
        ),
      ),
    );
  }
}
