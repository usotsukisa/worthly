import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/domain/wishlist_mapping_engine.dart';
import '../../core/theme/worthly_colors.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_format.dart';

Future<void> showSharePosterDialog(
  BuildContext context, {
  required String monthKey,
  required int avoidableCents,
  required WishlistMatchResult mapping,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _SharePosterDialog(
      monthKey: monthKey,
      avoidableCents: avoidableCents,
      mapping: mapping,
    ),
  );
}

class _SharePosterDialog extends StatefulWidget {
  const _SharePosterDialog({
    required this.monthKey,
    required this.avoidableCents,
    required this.mapping,
  });

  final String monthKey;
  final int avoidableCents;
  final WishlistMatchResult mapping;

  @override
  State<_SharePosterDialog> createState() => _SharePosterDialogState();
}

class _SharePosterDialogState extends State<_SharePosterDialog> {
  final _posterKey = GlobalKey();
  bool _hideAmount = false;
  bool _exporting = false;

  Future<void> _exportAndShare() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final boundary = _posterKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      final dir = await getTemporaryDirectory();
      final outPath = p.join(
        dir.path,
        'worthly_${widget.monthKey}_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      final file = File(outPath);
      await file.writeAsBytes(byteData.buffer.asUint8List());

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: 'Worthly · ${formatMonthLabel(widget.monthKey)}',
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('卡片已生成'),
          duration: Duration(milliseconds: 1300),
        ),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final m = widget.mapping;
    String matchText = '暂未标记不值支出';
    if (m.mode == MatchMode.fullCoverCombo && m.coveredItems.isNotEmpty) {
      final rem = (!_hideAmount && m.remainderCents > 0)
          ? ' · 余 ${formatMoneyPlain(m.remainderCents)}'
          : '';
      matchText = '等值于 ${m.coveredItems.first.title}$rem';
    } else if (m.mode == MatchMode.progressFill && m.focusItem != null) {
      matchText =
          '等值于 ${m.focusItem!.title} 的 ${(m.progressRatio * 100).round()}%';
    }

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      backgroundColor: c.surface,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _hideAmount = !_hideAmount),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Checkbox(
                        value: _hideAmount,
                        onChanged: (v) =>
                            setState(() => _hideAmount = v ?? false),
                        visualDensity: VisualDensity.compact,
                      ),
                      Text(
                        '隐藏金额',
                        style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                      ),
                    ],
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
            const SizedBox(height: 8),
            RepaintBoundary(
              key: _posterKey,
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: const Color(0xFF152B47),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'WORTHLY · ${formatMonthLabel(widget.monthKey)}',
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1.4,
                        color: const Color(0xFFF5F9FF).withValues(alpha: 0.65),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '本月已标不值',
                      style: TextStyle(
                        fontSize: 12,
                        color: const Color(0xFFF5F9FF).withValues(alpha: 0.75),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _hideAmount
                          ? '已隐藏'
                          : formatMoneyPlain(widget.avoidableCents),
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFF5F9FF),
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        matchText,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFFF5F9FF),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _exporting ? null : _exportAndShare,
              style: FilledButton.styleFrom(
                backgroundColor: c.brandStrong,
                foregroundColor: c.brandFg,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                _exporting ? '生成中…' : '导出并分享',
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
