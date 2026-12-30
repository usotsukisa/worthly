import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/theme/worthly_colors.dart';
import '../../providers/app_providers.dart';
import '../sync_account/sync_engine.dart';
import 'data_backup_service.dart';

Future<void> showBackupSyncSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _BackupSyncSheet(),
  );
}

class _BackupSyncSheet extends ConsumerStatefulWidget {
  const _BackupSyncSheet();

  @override
  ConsumerState<_BackupSyncSheet> createState() => _BackupSyncSheetState();
}

class _BackupSyncSheetState extends ConsumerState<_BackupSyncSheet> {
  bool _busy = false;
  final _endpointCtrl = TextEditingController();
  final _accountCtrl = TextEditingController();
  bool _editingSync = false;

  @override
  void dispose() {
    _endpointCtrl.dispose();
    _accountCtrl.dispose();
    super.dispose();
  }

  Future<void> _exportFile({
    required String content,
    required String fileName,
    required String successHint,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final dir = await getTemporaryDirectory();
      final outFile = File(p.join(dir.path, fileName));
      await outFile.writeAsString(content, encoding: utf8);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(outFile.path)]),
      );
      if (mounted) _toast(successHint);
    } catch (_) {
      if (mounted) _toast('导出失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportJson() async {
    final jsonStr =
        await DataBackupService.exportFullJson(ref.read(databaseProvider));
    final ts = DateTime.now().millisecondsSinceEpoch;
    await _exportFile(
      content: jsonStr,
      fileName: 'worthly_backup_$ts.json',
      successHint: '已导出完整备份',
    );
  }

  Future<void> _exportCsv() async {
    final csvStr = await DataBackupService.exportTransactionsCsv(
      ref.read(databaseProvider),
    );
    final ts = DateTime.now().millisecondsSinceEpoch;
    await _exportFile(
      content: csvStr,
      fileName: 'worthly_bills_$ts.csv',
      successHint: '已导出账单明细',
    );
  }

  Future<void> _restoreJson() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final files = Platform.isAndroid
          ? await FilePicker.pickFiles(type: FileType.any)
          : await FilePicker.pickFiles(
              type: FileType.custom,
              allowedExtensions: const ['json'],
            );
      if (files.isEmpty) return;
      final bytes = await files.first.readAsBytes();
      final raw = utf8.decode(bytes);
      final res = await DataBackupService.restoreFromJson(
        ref.read(databaseProvider),
        raw,
      );
      if (!mounted) return;
      _toast('已合并 ${res.transactionsMerged} 笔账单、${res.wishesMerged} 项心愿');
    } catch (_) {
      if (mounted) _toast('备份文件格式无效');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runManualSync() async {
    final db = ref.read(databaseProvider);
    final meta = await db.getSyncMetadata();
    if (meta == null || meta.endpointUrl.trim().isEmpty) {
      setState(() => _editingSync = true);
      return;
    }
    setState(() => _busy = true);
    try {
      final engine = SyncEngine(
        db: db,
        transport: HttpSyncTransport(baseUrl: meta.endpointUrl.trim()),
      );
      final res = await engine.syncNow();
      if (mounted) {
        _toast('已同步（拉取 ${res.pulledCount} · 推送 ${res.pushedCount}）');
      }
    } catch (_) {
      if (mounted) _toast('当前离线，改动已安全保留在本机');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmClearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final c = ctx.colors;
        return AlertDialog(
          backgroundColor: c.surface,
          title: Text('清空全部本地数据',
              style: TextStyle(fontSize: 16, color: c.textPrimary)),
          content: Text(
            '将删除全部账单、心愿与定期规则，建议先导出 JSON 备份。',
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('取消', style: TextStyle(color: c.textSecondary)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text('清空', style: TextStyle(color: c.avoidable)),
            ),
          ],
        );
      },
    );
    if (ok != true) return;
    await ref.read(databaseProvider).clearAllUserData();
    if (!mounted) return;
    Navigator.of(context).pop();
    _toast('已清空本地数据');
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(milliseconds: 1500)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final syncMeta = ref.watch(syncMetadataStreamProvider).value;
    final isSyncEnabled = syncMeta?.enabled ?? false;
    final lastSyncedAt = syncMeta?.lastSyncedAt;

    String syncSubtitle = '仅本机存储';
    if (isSyncEnabled) {
      if (lastSyncedAt != null) {
        final dt = DateTime.fromMillisecondsSinceEpoch(lastSyncedAt);
        syncSubtitle =
            '${syncMeta?.accountLabel.isNotEmpty == true ? '${syncMeta!.accountLabel} · ' : ''}'
            '${dt.month}/${dt.day} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      } else {
        syncSubtitle = syncMeta?.accountLabel.isNotEmpty == true
            ? '${syncMeta!.accountLabel} · 待同步'
            : '已开启 · 待同步';
      }
    }

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 18,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '数据与云同步',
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

          // Optional Cloud Sync Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.canvas,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('云同步（可选）',
                            style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: c.textPrimary)),
                        const SizedBox(height: 2),
                        Text(syncSubtitle,
                            style: TextStyle(
                                fontSize: 11.5, color: c.textSecondary)),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: () {
                            _accountCtrl.text = syncMeta?.accountLabel ?? '';
                            _endpointCtrl.text = syncMeta?.endpointUrl ?? '';
                            setState(() => _editingSync = !_editingSync);
                          },
                          style: TextButton.styleFrom(
                            backgroundColor: c.surface,
                            foregroundColor: c.textSecondary,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            minimumSize: Size.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: Text(_editingSync ? '收起' : '配置',
                              style: const TextStyle(fontSize: 11.5)),
                        ),
                        if (isSyncEnabled) ...[
                          const SizedBox(width: 6),
                          FilledButton(
                            onPressed: _busy ? null : _runManualSync,
                            style: FilledButton.styleFrom(
                              backgroundColor: c.brandStrong,
                              foregroundColor: c.brandFg,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('同步',
                                style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
                if (_editingSync) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _accountCtrl,
                    style: TextStyle(fontSize: 12.5, color: c.textPrimary),
                    decoration: _inputDeco(c, '账号标识（邮箱或手机号，可选）'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _endpointCtrl,
                    style: TextStyle(fontSize: 12.5, color: c.textPrimary),
                    decoration: _inputDeco(c, '同步服务地址，如 https://sync.example.com'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (isSyncEnabled)
                        TextButton(
                          onPressed: () async {
                            await ref
                                .read(databaseProvider)
                                .updateSyncMetadata(enabled: false);
                            setState(() => _editingSync = false);
                          },
                          child: Text('停用',
                              style:
                                  TextStyle(fontSize: 12, color: c.textSecondary)),
                        ),
                      const SizedBox(width: 6),
                      FilledButton(
                        onPressed: () async {
                          final url = _endpointCtrl.text.trim();
                          await ref.read(databaseProvider).updateSyncMetadata(
                                enabled: url.isNotEmpty,
                                accountLabel: _accountCtrl.text.trim(),
                                endpointUrl: url,
                              );
                          setState(() => _editingSync = false);
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: c.brandStrong,
                          foregroundColor: c.brandFg,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          minimumSize: Size.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text('保存',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Export & Restore Actions
          Container(
            decoration: BoxDecoration(
              color: c.canvas,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _ActionTile(
                  label: '导出完整备份（JSON）',
                  onTap: _busy ? null : _exportJson,
                ),
                Divider(height: 1, color: c.border),
                _ActionTile(
                  label: '从 JSON 备份恢复',
                  onTap: _busy ? null : _restoreJson,
                ),
                Divider(height: 1, color: c.border),
                _ActionTile(
                  label: '导出账单明细（CSV）',
                  onTap: _busy ? null : _exportCsv,
                ),
                Divider(height: 1, color: c.border),
                _ActionTile(
                  label: '清空全部本地数据',
                  color: c.avoidable,
                  onTap: _busy ? null : _confirmClearAll,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDeco(WorthlyColors c, String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 12, color: c.textTertiary),
      filled: true,
      fillColor: c.surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.label,
    required this.onTap,
    this.color,
  });

  final String label;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: color ?? c.textPrimary,
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: c.textTertiary),
          ],
        ),
      ),
    );
  }
}
