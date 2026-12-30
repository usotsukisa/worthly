import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/domain/insights_engine.dart';
import '../../core/theme/worthly_colors.dart';
import '../../core/utils/money_format.dart';
import '../../providers/app_providers.dart';
import '../app_update/app_update_sheet.dart';
import '../auto_record/auto_record_sheet.dart';
import '../backup/backup_sync_sheet.dart';
import '../import_csv/csv_import_sheet.dart';
import '../recurring/recurring_sheet.dart';
import 'budget_dialog.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final prefs = ref.watch(preferencesStreamProvider).value;
    final rules = ref.watch(recurringRulesStreamProvider).value ?? [];
    final updateInfo = ref.watch(availableUpdateProvider);
    final db = ref.read(databaseProvider);

    final budgetCents = prefs?.defaultMonthlyBudgetCents ?? 0;
    final launchToEntry = prefs?.launchToEntry ?? false;
    final hapticsEnabled = prefs?.hapticsEnabled ?? true;
    final themeMode = prefs?.themeMode ?? 'light';
    final autoRecordEnabled = prefs?.autoRecordEnabled ?? false;
    final autoRecordMode = prefs?.autoRecordMode ?? 'auto';

    final recTotals = InsightsEngine.computeRecurringTotals(
      rules
          .map((r) => RecurringRateItem(
                cycle: r.cycle,
                amountCents: r.amountCents,
                status: r.status,
              ))
          .toList(),
    );

    final hasUpdate = updateInfo?.hasActionableUpdate ?? false;
    final updateTrailing = hasUpdate && updateInfo?.manifest != null
        ? '有新版 v${updateInfo!.manifest!.version}'
        : '';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 108),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
          child: Text(
            '我的',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: c.textPrimary,
            ),
          ),
        ),

        // Core Settings Group
        Container(
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _SettingsNavRow(
                label: '定期与订阅',
                trailing:
                    '${recTotals.activeCount} 项 · ${formatMoneyPlain(recTotals.monthlyEquivalentCents)}/月',
                onTap: () => showRecurringSheet(context),
              ),
              Divider(height: 1, color: c.border),
              _SettingsNavRow(
                label: '自动记账',
                trailing: autoRecordEnabled
                    ? (autoRecordMode == 'confirm' ? '确认后入账' : '已开启')
                    : '未开启',
                trailingColor: autoRecordEnabled ? c.brand : c.textTertiary,
                onTap: () => showAutoRecordSheet(context),
              ),
              Divider(height: 1, color: c.border),
              _SettingsNavRow(
                label: '月度预算',
                trailing:
                    budgetCents > 0 ? formatMoneyPlain(budgetCents) : '未设置',
                trailingColor: budgetCents > 0 ? c.brand : c.textTertiary,
                onTap: () => showCustomBudgetDialog(
                  context,
                  ref,
                  currentBudgetCents: budgetCents,
                ),
              ),
              Divider(height: 1, color: c.border),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('启动直达记账',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: c.textPrimary)),
                    Switch.adaptive(
                      value: launchToEntry,
                      activeTrackColor: c.brandStrong,
                      onChanged: (v) =>
                          db.updatePreferences(launchToEntry: v),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: c.border),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('震动反馈',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: c.textPrimary)),
                    Switch.adaptive(
                      value: hapticsEnabled,
                      activeTrackColor: c.brandStrong,
                      onChanged: (v) =>
                          db.updatePreferences(hapticsEnabled: v),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: c.border),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('外观',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: c.textPrimary)),
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: c.surfaceSubtle,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        children: [
                          _ThemeOption(
                            label: '浅色',
                            active: themeMode == 'light',
                            onTap: () =>
                                db.updatePreferences(themeMode: 'light'),
                          ),
                          _ThemeOption(
                            label: '深色',
                            active: themeMode == 'dark',
                            onTap: () =>
                                db.updatePreferences(themeMode: 'dark'),
                          ),
                          _ThemeOption(
                            label: '系统',
                            active: themeMode == 'system',
                            onTap: () =>
                                db.updatePreferences(themeMode: 'system'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Import, Sync, Update & Initialization Group
        Container(
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _SettingsNavRow(
                label: '微信 / 支付宝账单导入',
                trailing: '',
                onTap: () => showCsvImportSheet(context),
              ),
              Divider(height: 1, color: c.border),
              _SettingsNavRow(
                label: '数据与云同步',
                trailing: '',
                onTap: () => showBackupSyncSheet(context),
              ),
              Divider(height: 1, color: c.border),
              _SettingsNavRow(
                label: '关于与更新',
                trailing: updateTrailing,
                trailingColor: hasUpdate ? c.brand : c.textTertiary,
                onTap: () => showAppUpdateSheet(context),
              ),
              Divider(height: 1, color: c.border),
              _SettingsNavRow(
                label: '重新初始化',
                labelColor: c.textSecondary,
                trailing: '清空数据',
                trailingColor: c.textTertiary,
                onTap: () => _confirmReinitialize(context, ref),
              ),
              Divider(height: 1, color: c.border),
              _SettingsNavRow(
                label: '载入体验示例',
                labelColor: c.textSecondary,
                trailing: '',
                onTap: () => _confirmLoadSample(context, ref),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _confirmReinitialize(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final c = ctx.colors;
        return AlertDialog(
          backgroundColor: c.surface,
          title: Text('清空数据并重新初始化',
              style: TextStyle(fontSize: 16, color: c.textPrimary)),
          content: Text(
            '将清空全部本地账单、定期与心愿，并回到起始初始化页面（可选空白起步或体验示例）。建议如有重要账单先导出备份。',
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('取消', style: TextStyle(color: c.textSecondary)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text('清空并初始化', style: TextStyle(color: c.avoidable)),
            ),
          ],
        );
      },
    );
    if (ok != true) return;
    await ref.read(databaseProvider).clearAllUserData(
          resetBudget: true,
          resetOnboarding: true,
        );
  }

  Future<void> _confirmLoadSample(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final c = ctx.colors;
        return AlertDialog(
          backgroundColor: c.surface,
          title: Text('载入体验示例',
              style: TextStyle(fontSize: 16, color: c.textPrimary)),
          content: Text(
            '将用体验示例替换当前本地账单、定期规则与心愿，便于预览比例尺与统计效果（后续可随时一键清除）。',
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('取消', style: TextStyle(color: c.textSecondary)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text('载入示例', style: TextStyle(color: c.brand)),
            ),
          ],
        );
      },
    );
    if (ok != true) return;
    final db = ref.read(databaseProvider);
    await db.seedSampleDataset();
    await db.syncDueRecurringTransactions();
    messenger.showSnackBar(
      const SnackBar(
        content: Text('已载入体验示例，可在账单顶部随时一键清除'),
        duration: Duration(milliseconds: 1600),
      ),
    );
  }
}

class _SettingsNavRow extends StatelessWidget {
  const _SettingsNavRow({
    required this.label,
    required this.trailing,
    required this.onTap,
    this.labelColor,
    this.trailingColor,
  });

  final String label;
  final String trailing;
  final VoidCallback onTap;
  final Color? labelColor;
  final Color? trailingColor;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: labelColor ?? c.textPrimary,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (trailing.isNotEmpty)
                  Text(
                    trailing,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: trailingColor ?? c.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right_rounded,
                    size: 18, color: c.textTertiary),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? c.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: active ? c.textPrimary : c.textSecondary,
          ),
        ),
      ),
    );
  }
}
