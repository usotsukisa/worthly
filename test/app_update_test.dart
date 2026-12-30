import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worthly/core/database/app_database.dart';
import 'package:worthly/features/app_update/app_update_service.dart';

void main() {
  group('SemVer & AppUpdateService', () {
    test('parses and orders semantic versions accurately', () {
      final v100 = SemVer.tryParse('1.0.0+1')!;
      final v120 = SemVer.tryParse('v1.2.0')!;
      final v1100 = SemVer.tryParse('v1.10.0-beta.1')!;

      expect(v100.compareTo(v120), lessThan(0));
      expect(v120.compareTo(v1100), lessThan(0));
      expect(SemVer.tryParse('invalid'), isNull);
    });

    test('parses GitHub Releases API JSON picking universal/arm64 APK', () {
      final manifest = ReleaseManifest.tryParseJson({
        'tag_name': 'v1.1.0',
        'html_url': 'https://github.com/usotsukisa/worthly/releases/tag/v1.1.0',
        'body': '- 修复已知问题\n- 优化比例尺动效',
        'assets': [
          {
            'name': 'SHA256SUMS.txt',
            'browser_download_url': 'https://example.com/SHA256SUMS.txt',
          },
          {
            'name': 'worthly-v1.1.0-universal.apk',
            'browser_download_url': 'https://example.com/worthly-v1.1.0-universal.apk',
          },
        ],
      });

      expect(manifest, isNotNull);
      expect(manifest!.version, '1.1.0');
      expect(
        manifest.downloadUrlForPlatform(isIos: false),
        'https://example.com/worthly-v1.1.0-universal.apk',
      );
      expect(
        manifest.downloadUrlForPlatform(isIos: true),
        'https://github.com/usotsukisa/worthly/releases/tag/v1.1.0',
      );
    });

    test('parses custom version.json and evaluates update decisions cleanly', () {
      final manifest = ReleaseManifest.tryParseJson({
        'version': '1.2.0',
        'min_supported_version': '1.1.0',
        'notes': '支持自定义月度预算与定期订阅',
        'android_url': 'https://cdn.example.com/worthly-1.2.0.apk',
        'ios_url': 'https://testflight.apple.com/join/demo',
      })!;

      // Up to date
      expect(
        AppUpdateService.evaluate(currentVersion: '1.2.0', manifest: manifest),
        UpdateStatus.upToDate,
      );

      // Available for 1.1.0
      expect(
        AppUpdateService.evaluate(currentVersion: '1.1.0', manifest: manifest),
        UpdateStatus.available,
      );

      // Ignored when user chose to skip 1.2.0 and meets min_supported_version
      expect(
        AppUpdateService.evaluate(
          currentVersion: '1.1.0',
          manifest: manifest,
          ignoredVersion: '1.2.0',
        ),
        UpdateStatus.ignored,
      );

      // Below min_supported_version overrides ignore flag
      expect(
        AppUpdateService.evaluate(
          currentVersion: '1.0.0',
          manifest: manifest,
          ignoredVersion: '1.2.0',
        ),
        UpdateStatus.recommendedUpgrade,
      );
    });

    test('enforces 24h silent auto-check throttle', () {
      final now = DateTime(2026, 12, 30, 12, 0);
      expect(AppUpdateService.shouldAutoCheck(null, now: now), isTrue);
      expect(
        AppUpdateService.shouldAutoCheck(
          now.subtract(const Duration(hours: 6)).millisecondsSinceEpoch,
          now: now,
        ),
        isFalse,
      );
      expect(
        AppUpdateService.shouldAutoCheck(
          now.subtract(const Duration(hours: 25)).millisecondsSinceEpoch,
          now: now,
        ),
        isTrue,
      );
    });

    test('persists ignoredUpdateVersion and updateFeedUrl in Drift v4',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized(seedDemoIfEmpty: false);
      addTearDown(db.close);

      await db.updatePreferences(
        ignoredUpdateVersion: '1.2.0',
        updateFeedUrl: 'https://cdn.example.com/version.json',
        lastUpdateCheckAt: 1735531200000,
      );

      final prefs = await db.getPreferences();
      expect(prefs?.ignoredUpdateVersion, '1.2.0');
      expect(prefs?.updateFeedUrl, 'https://cdn.example.com/version.json');
      expect(prefs?.lastUpdateCheckAt, 1735531200000);
    });

    test('release AndroidManifest declares INTERNET and https queries', () {
      final manifestFile = File('android/app/src/main/AndroidManifest.xml');
      final content = manifestFile.readAsStringSync();
      expect(content, contains('android.permission.INTERNET'));
      expect(content, contains('android:scheme="https"'));
      expect(
        AppUpdateService.fallbackFeedUrl,
        endsWith('/releases/latest/download/version.json'),
      );
    });

    test('races multiple mirrors and succeeds when GitHub fails but CDN responds',
        () async {
      final manifest = await AppUpdateService.fetchLatestManifest(
        '',
        httpGet: (url, headers) async {
          if (url.contains('fastly.jsdelivr.net')) {
            return (
              statusCode: 200,
              body:
                  '{"version":"1.0.3","notes":"CDN fast hit","android_url":"https://example.com/app.apk"}',
            );
          }
          throw const SocketException('Connection timed out');
        },
      );

      expect(manifest, isNotNull);
      expect(manifest!.version, '1.0.3');
      expect(manifest.releaseNotes, 'CDN fast hit');
    });

    test('throws classified UpdateFetchException when all mirrors fail',
        () async {
      await expectLater(
        AppUpdateService.fetchLatestManifest(
          '',
          httpGet: (url, headers) async {
            throw const SocketException('Failed host lookup: api.github.com');
          },
        ),
        throwsA(
          isA<UpdateFetchException>()
              .having((e) => e.reason, 'reason', '域名解析失败'),
        ),
      );
    });
  });
}
