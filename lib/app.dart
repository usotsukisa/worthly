import 'dart:async';
import 'dart:io';
import 'package:app_links/app_links.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'core/theme/worthly_colors.dart';
import 'core/theme/worthly_theme.dart';
import 'core/utils/date_utils.dart';
import 'core/utils/money_format.dart';
import 'features/app_update/app_update_service.dart';
import 'features/auto_record/auto_record_bridge.dart';
import 'features/insights/insights_screen.dart';
import 'features/ledger/ledger_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/quick_entry/quick_entry_sheet.dart';
import 'features/settings/settings_screen.dart';
import 'features/shortcut/deep_link_parser.dart';
import 'features/shortcut/shortcut_confirm_sheet.dart';
import 'features/wishlist/wishlist_screen.dart';
import 'providers/app_providers.dart';

class WorthlyApp extends ConsumerWidget {
  const WorthlyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefsAsync = ref.watch(preferencesStreamProvider);
    final prefs = prefsAsync.value;
    final themeMode = switch (prefs?.themeMode) {
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light,
    };

    Widget home;
    if (prefs == null) {
      home = Builder(
        builder: (ctx) => Scaffold(backgroundColor: ctx.colors.canvas),
      );
    } else if (!prefs.onboardingCompleted) {
      home = const OnboardingScreen();
    } else {
      home = const _WorthlyShell();
    }

    return MaterialApp(
      title: 'Worthly 衡值',
      debugShowCheckedModeBanner: false,
      theme: WorthlyTheme.light(),
      darkTheme: WorthlyTheme.dark(),
      themeMode: themeMode,
      home: home,
    );
  }
}

class _WorthlyShell extends ConsumerStatefulWidget {
  const _WorthlyShell();

  @override
  ConsumerState<_WorthlyShell> createState() => _WorthlyShellState();
}

class _WorthlyShellState extends ConsumerState<_WorthlyShell>
    with WidgetsBindingObserver {
  bool _launchedQuickEntry = false;
  bool _drainingAutoRecord = false;
  StreamSubscription<Uri>? _linkSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AutoRecordBridge.instance.setOnPendingCapture(_drainAutoRecordedNotifications);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final handledLink = await _initDeepLinks();
      final prefs = await ref.read(databaseProvider).getPreferences();
      await AutoRecordBridge.instance.syncConfig(
        enabled: prefs?.autoRecordEnabled ?? false,
        mode: prefs?.autoRecordMode ?? 'auto',
      );
      if (!handledLink && mounted) {
        if ((prefs?.launchToEntry ?? false) && !_launchedQuickEntry && mounted) {
          _launchedQuickEntry = true;
          await showQuickEntrySheet(context);
        }
      }
      unawaited(_drainAutoRecordedNotifications());
      unawaited(_silentUpdateCheck());
    });
  }

  Future<void> _drainAutoRecordedNotifications() async {
    if (_drainingAutoRecord || !mounted) return;
    _drainingAutoRecord = true;
    try {
      final db = ref.read(databaseProvider);
      final prefs = await db.getPreferences();
      if (prefs == null || !prefs.autoRecordEnabled) return;

      final summary = await AutoRecordBridge.instance.drainAndProcess(
        db,
        enabled: prefs.autoRecordEnabled,
        mode: prefs.autoRecordMode,
      );
      if (!mounted) return;

      if (summary.recordedCount > 0) {
        if (summary.lastRecorded != null) {
          ref
              .read(activeMonthProvider.notifier)
              .setMonth(monthKeyOf(summary.lastRecorded!.occurredAt));
        }
        final single = summary.recordedCount == 1 ? summary.lastRecorded : null;
        final singleId = summary.recordedCount == 1 ? summary.lastRecordedId : null;
        final msg = single != null
            ? '已自动记账 ${formatMoneyPlain(single.amountCents)} · ${single.note}'
            : '已自动记账 ${summary.recordedCount} 笔';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            duration: const Duration(milliseconds: 3000),
            action: singleId != null
                ? SnackBarAction(
                    label: '撤销',
                    onPressed: () => db.softDeleteTransaction(singleId),
                  )
                : null,
          ),
        );
      }

      for (final pending in summary.pendingConfirmations) {
        if (!mounted) break;
        await showShortcutConfirmDialog(
          context,
          QuickAddDeepLink(
            amountCents: pending.amountCents,
            note: pending.note,
            categoryId: pending.categoryId,
            type: pending.type,
            cycle: 'once',
            occurredAt: pending.occurredAt,
            source: 'auto_notification',
            externalFingerprint: pending.fingerprint,
          ),
        );
      }
    } finally {
      _drainingAutoRecord = false;
    }
  }

  Future<void> _silentUpdateCheck() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      final db = ref.read(databaseProvider);
      final prefs = await db.getPreferences();
      if (!AppUpdateService.shouldAutoCheck(prefs?.lastUpdateCheckAt)) return;
      final info = await PackageInfo.fromPlatform();
      final feed = prefs?.updateFeedUrl.trim().isNotEmpty == true
          ? prefs!.updateFeedUrl.trim()
          : AppUpdateService.defaultFeedUrl;
      final manifest = await AppUpdateService.fetchLatestManifest(feed);
      await db.updatePreferences(
        lastUpdateCheckAt: DateTime.now().millisecondsSinceEpoch,
      );
      if (manifest == null || !mounted) return;
      final status = AppUpdateService.evaluate(
        currentVersion: info.version,
        manifest: manifest,
        ignoredVersion: prefs?.ignoredUpdateVersion ?? '',
      );
      if (status == UpdateStatus.available ||
          status == UpdateStatus.recommendedUpgrade) {
        ref.read(availableUpdateProvider.notifier).setResult(
              UpdateCheckResult(
                currentVersion: info.version,
                status: status,
                manifest: manifest,
              ),
            );
      }
    } catch (_) {
      // Strictly silent when offline or rate-limited.
    }
  }

  @override
  void dispose() {
    AutoRecordBridge.instance.setOnPendingCapture(null);
    WidgetsBinding.instance.removeObserver(this);
    _linkSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(databaseProvider).syncDueRecurringTransactions();
      unawaited(_drainAutoRecordedNotifications());
    }
  }

  Future<bool> _initDeepLinks() async {
    try {
      final appLinks = AppLinks();
      _linkSub = appLinks.uriLinkStream.listen(_handleIncomingUri);
      final initial = await appLinks.getInitialLink();
      if (initial != null && mounted) {
        return _handleIncomingUri(initial);
      }
    } catch (_) {
      // Platform channel unavailable in headless unit/widget tests.
    }
    return false;
  }

  bool _handleIncomingUri(Uri uri) {
    if (!mounted) return false;
    final parsed = DeepLinkParser.parse(uri);
    if (parsed == null) return false;
    if (parsed is QuickAddDeepLink) {
      showShortcutConfirmDialog(context, parsed);
      return true;
    }
    if (parsed is QuickEntryDeepLink) {
      showQuickEntrySheet(context, initialAiMode: parsed.aiMode);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tabIndex = ref.watch(activeTabProvider);

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: tabIndex,
          children: const [
            LedgerScreen(),
            InsightsScreen(),
            WishlistScreen(),
            SettingsScreen(),
          ],
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: GestureDetector(
        onLongPress: () => showQuickEntrySheet(context, initialAiMode: true),
        child: FloatingActionButton(
          elevation: 3,
          backgroundColor: c.brandStrong,
          foregroundColor: c.brandFg,
          shape: const CircleBorder(),
          tooltip: '记一笔',
          onPressed: () => showQuickEntrySheet(context),
          child: const Icon(Icons.add_rounded, size: 28),
        ),
      ),
      bottomNavigationBar: BottomAppBar(
        height: 64,
        padding: EdgeInsets.zero,
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.border)),
          ),
          child: Row(
            children: [
              _NavItem(
                icon: Icons.format_list_bulleted_rounded,
                label: '账单',
                active: tabIndex == 0,
                onTap: () => ref.read(activeTabProvider.notifier).select(0),
              ),
              _NavItem(
                icon: Icons.bar_chart_rounded,
                label: '统计',
                active: tabIndex == 1,
                onTap: () => ref.read(activeTabProvider.notifier).select(1),
              ),
              const SizedBox(width: 64),
              _NavItem(
                icon: Icons.star_outline_rounded,
                label: '心愿',
                active: tabIndex == 2,
                onTap: () => ref.read(activeTabProvider.notifier).select(2),
              ),
              _NavItem(
                icon: Icons.tune_rounded,
                label: '我的',
                active: tabIndex == 3,
                onTap: () => ref.read(activeTabProvider.notifier).select(3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = active ? c.brand : c.textTertiary;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
