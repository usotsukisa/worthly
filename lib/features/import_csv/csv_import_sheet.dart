import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/theme/worthly_colors.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_format.dart';
import '../../providers/app_providers.dart';
import 'csv_bill_parser.dart';

Future<void> showCsvImportSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _CsvImportSheet(),
  );
}

class _CsvImportSheet extends ConsumerStatefulWidget {
  const _CsvImportSheet();

  @override
  ConsumerState<_CsvImportSheet> createState() => _CsvImportSheetState();
}

class _CsvImportSheetState extends ConsumerState<_CsvImportSheet> {
  bool _parsing = false;
  String? _errorMsg;
  CsvImportAnalysis? _analysis;
  final Set<String> _selectedFingerprints = {};
  final Set<String> _selectedRecurringKeys = {};

  Future<void> _pickAndParseFile() async {
    setState(() {
      _parsing = true;
      _errorMsg = null;
    });
    try {
      // Android OEM SAF pickers frequently gray out .csv under FileType.custom MIME filters.
      final files = Platform.isAndroid
          ? await FilePicker.pickFiles(type: FileType.any)
          : await FilePicker.pickFiles(
              type: FileType.custom,
              allowedExtensions: const ['csv', 'txt'],
            );
      if (files.isEmpty) {
        if (mounted) setState(() => _parsing = false);
        return;
      }
      final picked = files.first;
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) {
        throw const FormatException('无法读取文件内容');
      }
      await _analyzeBytes(bytes, picked.name);
    } catch (e) {
      if (mounted) {
        setState(() {
          _parsing = false;
          _errorMsg = e is FormatException ? e.message : '账单格式暂不支持，请确认导出为 CSV 文件';
        });
      }
    }
  }

  Future<void> _loadSampleBill() async {
    setState(() {
      _parsing = true;
      _errorMsg = null;
    });
    final sampleStr = CsvBillParser.buildSampleWechatCsv();
    await _analyzeBytes(
      Uint8List(0),
      '微信账单示例.csv',
      rawTextOverride: sampleStr,
    );
  }

  Future<void> _analyzeBytes(
    Uint8List bytes,
    String fileName, {
    String? rawTextOverride,
  }) async {
    try {
      final parsed = rawTextOverride != null
          ? await Isolate.run(() => CsvBillParser.parseString(rawTextOverride))
          : await Isolate.run(() => CsvBillParser.parseBytes(bytes));

      final db = ref.read(databaseProvider);
      final fingerprints = await db.getExistingFingerprints();
      final activeTxs = await db.getActiveTransactions();
      final activeRules = await db.getActiveRecurringRules();

      final localSnapshots = activeTxs
          .map((t) => LocalTxSnapshot(
                type: t.type,
                amountCents: t.amountCents,
                occurredAt: DateTime.fromMillisecondsSinceEpoch(t.occurredAt),
                note: t.note,
                categoryId: t.categoryId,
              ))
          .toList();

      final ruleKeys = activeRules
          .map((r) => '${r.title.trim().toLowerCase()}|${r.amountCents}')
          .toSet();

      final analysis = CsvBillParser.analyzeForImport(
        parsed: parsed,
        fileName: fileName,
        existingFingerprints: fingerprints,
        existingLocalTxs: localSnapshots,
        existingRecurringKeys: ruleKeys,
      );

      if (!mounted) return;
      setState(() {
        _parsing = false;
        _analysis = analysis;
        _selectedFingerprints
          ..clear()
          ..addAll(analysis.items
              .where((e) => e.defaultSelected)
              .map((e) => e.tx.fingerprint));
        _selectedRecurringKeys
          ..clear()
          ..addAll(analysis.discoveredRecurring
              .map((r) => '${r.title.toLowerCase()}|${r.amountCents}'));
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _parsing = false;
          _errorMsg = e is FormatException ? e.message : '解析失败，请重试';
        });
      }
    }
  }

  Future<void> _commitImport() async {
    final analysis = _analysis;
    if (analysis == null) return;
    final chosen = analysis.items
        .where((i) => _selectedFingerprints.contains(i.tx.fingerprint))
        .toList();
    if (chosen.isEmpty) return;

    final chosenRules = analysis.discoveredRecurring
        .where((r) =>
            _selectedRecurringKeys.contains('${r.title.toLowerCase()}|${r.amountCents}'))
        .map((r) => (
              title: r.title,
              amountCents: r.amountCents,
              categoryId: r.categoryId,
              billingDay: r.billingDay,
            ))
        .toList();

    final res = await ref.read(databaseProvider).commitCsvImportBatch(
          source: analysis.source.dbKey,
          fileName: analysis.fileName,
          skippedDuplicateCount: analysis.exactDuplicateCount,
          items: chosen
              .map((i) => (
                    type: i.tx.type,
                    amountCents: i.tx.amountCents,
                    categoryId: i.tx.categoryId,
                    occurredAt: i.tx.occurredAt,
                    note: i.tx.note,
                    externalFingerprint: i.tx.fingerprint,
                  ))
              .toList(),
          newRecurringRules: chosenRules,
        );

    if (!mounted) return;
    Navigator.of(context).pop();
    final msg = res.createdRecurringCount > 0
        ? '已导入 ${res.importedCount} 笔并新增 ${res.createdRecurringCount} 项定期'
        : '已导入 ${res.importedCount} 笔';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(milliseconds: 1600)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final categories = ref.watch(categoriesStreamProvider).value ?? [];
    final catMap = {for (final cat in categories) cat.id: cat.name};

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 18,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.84,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '微信 / 支付宝账单导入',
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
            const SizedBox(height: 12),

            if (_parsing)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
              )
            else if (_analysis == null) ...[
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
                    Text('导出步骤',
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary)),
                    const SizedBox(height: 8),
                    Text(
                      '1. 微信：我 → 服务 → 钱包 → 账单 → 常见问题 → 下载账单（用于个人对账）\n'
                      '2. 支付宝：我的 → 账单 → 右上角更多 → 开具交易流水证明（用于个人对账）\n'
                      '3. 解压得到 CSV 文件后在此选取',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.55,
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (_errorMsg != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorMsg!,
                  style: TextStyle(fontSize: 12, color: c.avoidable),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _pickAndParseFile,
                style: FilledButton.styleFrom(
                  backgroundColor: c.brandStrong,
                  foregroundColor: c.brandFg,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text('选择 CSV 账单文件',
                    style:
                        TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _loadSampleBill,
                style: TextButton.styleFrom(
                  foregroundColor: c.textSecondary,
                ),
                child: const Text('试导示例账单', style: TextStyle(fontSize: 12.5)),
              ),
            ] else ...[
              // Summary line
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: c.canvas,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${_analysis!.source.displayName} · 可导入 ${_analysis!.items.length} 笔',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: c.textPrimary),
                    ),
                    Text(
                      '已过滤 ${_analysis!.exactDuplicateCount + _analysis!.skippedNeutralCount} 笔',
                      style: TextStyle(fontSize: 11.5, color: c.textTertiary),
                    ),
                  ],
                ),
              ),
              if (_analysis!.discoveredRecurring.isNotEmpty) ...[
                const SizedBox(height: 10),
                ..._analysis!.discoveredRecurring.map((r) {
                  final key = '${r.title.toLowerCase()}|${r.amountCents}';
                  final checked = _selectedRecurringKeys.contains(key);
                  return Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: c.brandSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: CheckboxListTile(
                      value: checked,
                      onChanged: (v) {
                        setState(() {
                          if (v ?? false) {
                            _selectedRecurringKeys.add(key);
                          } else {
                            _selectedRecurringKeys.remove(key);
                          }
                        });
                      },
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        '${r.title} ${formatMoneyPlain(r.amountCents)} 设为每月定期',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: c.brand,
                        ),
                      ),
                      subtitle: Text(
                        '连续 ${r.monthsSeen} 个月出现 · 每月 ${r.billingDay} 日',
                        style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                      ),
                    ),
                  );
                }),
              ],
              const SizedBox(height: 10),
              Flexible(
                child: _analysis!.items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text('没有需要新增的账单',
                              style: TextStyle(
                                  fontSize: 13, color: c.textTertiary)),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: _analysis!.items.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: c.border),
                        itemBuilder: (context, idx) {
                          final item = _analysis!.items[idx];
                          final selected = _selectedFingerprints
                              .contains(item.tx.fingerprint);
                          final suspected = item.duplicateKind ==
                              ImportDuplicateKind.suspectedManual;

                          return CheckboxListTile(
                            value: selected,
                            onChanged: (v) {
                              setState(() {
                                if (v ?? false) {
                                  _selectedFingerprints
                                      .add(item.tx.fingerprint);
                                } else {
                                  _selectedFingerprints
                                      .remove(item.tx.fingerprint);
                                }
                              });
                            },
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(
                              item.tx.note,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: suspected
                                    ? c.textTertiary
                                    : c.textPrimary,
                              ),
                            ),
                            subtitle: Text(
                              '${catMap[item.tx.categoryId] ?? ''} · ${formatDayHeader(item.tx.occurredAt)}${suspected ? ' · 疑似重复' : ''}',
                              style: TextStyle(
                                  fontSize: 11, color: c.textTertiary),
                            ),
                            secondary: MoneyText(
                              cents: item.tx.amountCents,
                              fontSize: 13.5,
                              compact: true,
                              sign: item.tx.type == 'income' ? '+' : '',
                              color: item.tx.type == 'income'
                                  ? c.worthwhile
                                  : (suspected
                                      ? c.textTertiary
                                      : c.textPrimary),
                            ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() => _analysis = null),
                    style: TextButton.styleFrom(
                      backgroundColor: c.surfaceSubtle,
                      foregroundColor: c.textSecondary,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('重选', style: TextStyle(fontSize: 13)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: _selectedFingerprints.isEmpty
                          ? null
                          : _commitImport,
                      style: FilledButton.styleFrom(
                        backgroundColor: c.brandStrong,
                        foregroundColor: c.brandFg,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        '确认导入 (${_selectedFingerprints.length} 笔)',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
