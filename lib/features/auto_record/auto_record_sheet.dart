import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/theme/worthly_colors.dart';
import '../../providers/app_providers.dart';
import 'auto_record_bridge.dart';

Future<void> showAutoRecordSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _AutoRecordSheet(),
  );
}

class _AutoRecordSheet extends ConsumerStatefulWidget {
  const _AutoRecordSheet();

  @override
  ConsumerState<_AutoRecordSheet> createState() => _AutoRecordSheetState();
}

class _AutoRecordSheetState extends ConsumerState<_AutoRecordSheet>
    with WidgetsBindingObserver {
  bool _hasPermission = false;
  bool _checkingPermission = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPermission();
    }
  }

  Future<void> _refreshPermission() async {
    final granted = await AutoRecordBridge.instance.hasNotificationPermission();
    if (!mounted) return;
    setState(() {
      _hasPermission = granted;
      _checkingPermission = false;
    });
  }

  Future<void> _setEnabled(bool enabled, String currentMode) async {
    await ref.read(databaseProvider).updatePreferences(
          autoRecordEnabled: enabled,
        );
    await AutoRecordBridge.instance.syncConfig(
      enabled: enabled,
      mode: currentMode,
    );
    if (enabled && AutoRecordBridge.instance.isAndroid && !_hasPermission) {
      await AutoRecordBridge.instance.openNotificationSettings();
    }
  }

  Future<void> _setMode(String mode, bool currentEnabled) async {
    await ref.read(databaseProvider).updatePreferences(
          autoRecordMode: mode,
        );
    await AutoRecordBridge.instance.syncConfig(
      enabled: currentEnabled,
      mode: mode,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final prefs = ref.watch(preferencesStreamProvider).value;
    final enabled = prefs?.autoRecordEnabled ?? false;
    final mode = prefs?.autoRecordMode ?? 'auto';
    final isAndroid = AutoRecordBridge.instance.isAndroid;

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
                '自动记账',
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
          const SizedBox(height: 6),
          Text(
            isAndroid
                ? '纯本地识别微信支付、支付宝、云闪付与银行动账通知，不读取普通聊天与验证码，零云端上传。'
                : '通知栏自动记账仅支持 Android；当前设备可通过微信 / 支付宝账单导入补录。',
            style: TextStyle(
              fontSize: 12.5,
              color: c.textSecondary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),

          if (isAndroid) ...[
            // Master switch card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: c.canvas,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: c.border),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '开启通知自动记账',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: c.textPrimary,
                    ),
                  ),
                  Switch.adaptive(
                    value: enabled,
                    activeTrackColor: c.brandStrong,
                    onChanged: (v) => _setEnabled(v, mode),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Notification listener permission status card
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
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: _checkingPermission
                                  ? c.textTertiary
                                  : (_hasPermission
                                      ? c.worthwhile
                                      : c.avoidable),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _checkingPermission
                                ? '检查系统授权中…'
                                : (_hasPermission
                                    ? '通知使用权已开启'
                                    : '需要系统通知使用权'),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: c.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      TextButton(
                        onPressed: () =>
                            AutoRecordBridge.instance.openNotificationSettings(),
                        style: TextButton.styleFrom(
                          backgroundColor:
                              _hasPermission ? c.surfaceSubtle : c.brandSoft,
                          foregroundColor:
                              _hasPermission ? c.textSecondary : c.brand,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          _hasPermission ? '管理' : '去开启',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  if (!_checkingPermission && !_hasPermission) ...[
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            'Android 13+ 安装包若开关呈灰色，先点右侧「应用信息」→ 右上角菜单 →「允许受限设置」后再返回开启。',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.textTertiary,
                              height: 1.4,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => AutoRecordBridge.instance
                              .openAppDetailsSettings(),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 2),
                            child: Text(
                              '应用信息',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: c.brand,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Mode selector
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 8),
              child: Text(
                '入账方式',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: c.textSecondary,
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: _ModeOption(
                    title: '静默自动入账',
                    subtitle: '付款后直接写入账本',
                    selected: mode != 'confirm',
                    onTap: () => _setMode('auto', enabled),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ModeOption(
                    title: '入账前确认',
                    subtitle: '发轻提醒，点开核对分类',
                    selected: mode == 'confirm',
                    onTap: () => _setMode('confirm', enabled),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ModeOption extends StatelessWidget {
  const _ModeOption({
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
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? c.brandSoft : c.canvas,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? c.brand : c.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? c.brand : c.textPrimary,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 11.5,
                color: c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
