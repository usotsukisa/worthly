import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme/worthly_colors.dart';
import '../../providers/app_providers.dart';
import 'app_update_service.dart';

Future<void> showAppUpdateSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _AppUpdateSheet(),
  );
}

class _AppUpdateSheet extends ConsumerStatefulWidget {
  const _AppUpdateSheet();

  @override
  ConsumerState<_AppUpdateSheet> createState() => _AppUpdateSheetState();
}

class _AppUpdateSheetState extends ConsumerState<_AppUpdateSheet> {
  String _currentVersion = '1.0.0';
  bool _checking = false;
  bool _checkFailed = false;
  String? _statusMessage;
  bool _showFeedConfig = false;
  final _feedCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  @override
  void dispose() {
    _feedCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted && info.version.isNotEmpty) {
        setState(() => _currentVersion = info.version);
      }
    } catch (_) {
      // Fallback version used in unit/widget test environments.
    }
  }

  Future<void> _manualCheck() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _checkFailed = false;
      _statusMessage = null;
    });
    try {
      final db = ref.read(databaseProvider);
      final prefs = await db.getPreferences();
      final feed = prefs?.updateFeedUrl.trim().isNotEmpty == true
          ? prefs!.updateFeedUrl.trim()
          : AppUpdateService.defaultFeedUrl;
      final manifest = await AppUpdateService.fetchLatestManifest(feed);
      await db.updatePreferences(
        lastUpdateCheckAt: DateTime.now().millisecondsSinceEpoch,
      );

      if (!mounted) return;
      if (manifest == null) {
        setState(() => _statusMessage = '暂未发现新版本');
        return;
      }

      final status = AppUpdateService.evaluate(
        currentVersion: _currentVersion,
        manifest: manifest,
      );
      final result = UpdateCheckResult(
        currentVersion: _currentVersion,
        status: status,
        manifest: manifest,
      );
      ref.read(availableUpdateProvider.notifier).setResult(result);

      if (status == UpdateStatus.upToDate) {
        setState(() => _statusMessage = '已是最新版本');
      }
    } on UpdateFetchException catch (e) {
      if (mounted) {
        setState(() {
          _checkFailed = true;
          _statusMessage = '无法连接更新源（${e.reason}）';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _checkFailed = true;
          _statusMessage = '当前无法连接更新源，请检查网络或稍后重试';
        });
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) {
        await launchUrl(uri, mode: LaunchMode.platformDefault);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('无法打开链接，请手动前往发布页下载'),
            duration: Duration(milliseconds: 1600),
          ),
        );
      }
    }
  }

  Future<void> _openDownload(ReleaseManifest manifest) async {
    final isIos = Platform.isIOS;
    final url = manifest.downloadUrlForPlatform(isIos: isIos);
    await _openUrl(url);
  }

  Future<void> _ignoreVersion(String version) async {
    await ref
        .read(databaseProvider)
        .updatePreferences(ignoredUpdateVersion: version);
    ref.read(availableUpdateProvider.notifier).clear();
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已忽略 v$version'),
        duration: const Duration(milliseconds: 1300),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final prefs = ref.watch(preferencesStreamProvider).value;
    final update = ref.watch(availableUpdateProvider);
    final hasUpdate = update != null &&
        update.manifest != null &&
        (update.status == UpdateStatus.available ||
            update.status == UpdateStatus.recommendedUpgrade);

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
                '关于与更新',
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

          // Current Version Row
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: c.canvas,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.border),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Worthly 衡值',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '当前版本 v$_currentVersion',
                      style: TextStyle(
                        fontSize: 12,
                        color: c.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                FilledButton(
                  onPressed: _checking ? null : _manualCheck,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.brandSoft,
                    foregroundColor: c.brand,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    minimumSize: Size.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    _checking ? '检查中…' : '检查更新',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),

          if (_statusMessage != null) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ),
                if (_checkFailed)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _openUrl(AppUpdateService.defaultReleasePageUrl),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      child: Text(
                        '打开发布页',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: c.brand,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],

          if (hasUpdate) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: c.canvas,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: c.brandBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '发现新版本',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                      Text(
                        'v$_currentVersion → v${update.manifest!.version}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: c.brand,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    update.manifest!.releaseNotes,
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      if (update.status != UpdateStatus.recommendedUpgrade) ...[
                        TextButton(
                          onPressed: () =>
                              _ignoreVersion(update.manifest!.version),
                          style: TextButton.styleFrom(
                            backgroundColor: c.surface,
                            foregroundColor: c.textSecondary,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text('忽略此版本',
                              style: TextStyle(fontSize: 12.5)),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: FilledButton(
                          onPressed: () => _openDownload(update.manifest!),
                          style: FilledButton.styleFrom(
                            backgroundColor: c.brandStrong,
                            foregroundColor: c.brandFg,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text(
                            '前往更新',
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),
          // Quiet optional custom feed URL config
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              _feedCtrl.text = prefs?.updateFeedUrl ?? '';
              setState(() => _showFeedConfig = !_showFeedConfig);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('更新源配置（可选）',
                      style: TextStyle(fontSize: 12, color: c.textTertiary)),
                  Icon(
                    _showFeedConfig
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: c.textTertiary,
                  ),
                ],
              ),
            ),
          ),
          if (_showFeedConfig) ...[
            const SizedBox(height: 6),
            TextField(
              controller: _feedCtrl,
              style: TextStyle(fontSize: 12, color: c.textPrimary),
              decoration: InputDecoration(
                hintText: AppUpdateService.defaultFeedUrl,
                hintStyle: TextStyle(fontSize: 11, color: c.textTertiary),
                filled: true,
                fillColor: c.canvas,
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  await ref
                      .read(databaseProvider)
                      .updatePreferences(updateFeedUrl: _feedCtrl.text.trim());
                  if (!mounted) return;
                  setState(() => _showFeedConfig = false);
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('已保存更新源'),
                      duration: Duration(milliseconds: 1200),
                    ),
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: c.brandStrong,
                  foregroundColor: c.brandFg,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  minimumSize: Size.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('保存',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
