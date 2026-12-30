import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';

class SemVer implements Comparable<SemVer> {
  const SemVer(this.major, this.minor, this.patch);

  final int major;
  final int minor;
  final int patch;

  /// Parses strings like `1.2.3`, `v1.2.3`, `1.2.3+4`, `v1.2.0-beta.1`.
  static SemVer? tryParse(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final core = cleaned.split(RegExp(r'[+\-]')).first;
    final parts = core.split('.');
    if (parts.isEmpty) return null;
    final major = int.tryParse(parts[0]);
    if (major == null) return null;
    final minor = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    final patch = parts.length > 2 ? int.tryParse(parts[2]) ?? 0 : 0;
    return SemVer(major, minor, patch);
  }

  @override
  int compareTo(SemVer other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  @override
  String toString() => '$major.$minor.$patch';
}

enum UpdateStatus {
  upToDate,
  available,
  ignored,
  recommendedUpgrade,
}

class ReleaseManifest {
  const ReleaseManifest({
    required this.version,
    required this.releaseNotes,
    required this.releasePageUrl,
    this.minSupportedVersion,
    this.androidUrl,
    this.iosUrl,
    this.sha256,
  });

  final String version;
  final String? minSupportedVersion;
  final String releaseNotes;
  final String releasePageUrl;
  final String? androidUrl;
  final String? iosUrl;
  final String? sha256;

  String downloadUrlForPlatform({required bool isIos}) {
    if (isIos) {
      return (iosUrl != null && iosUrl!.isNotEmpty) ? iosUrl! : releasePageUrl;
    }
    return (androidUrl != null && androidUrl!.isNotEmpty)
        ? androidUrl!
        : releasePageUrl;
  }

  /// Auto-parses BOTH GitHub Releases API JSON and lightweight static `version.json`.
  static ReleaseManifest? tryParseJson(Map<String, dynamic> json) {
    // Format A: GitHub Releases API (/repos/{owner}/{repo}/releases/latest)
    if (json.containsKey('tag_name')) {
      final rawTag = (json['tag_name'] as String? ?? '').trim();
      final ver = SemVer.tryParse(rawTag);
      if (ver == null) return null;
      final htmlUrl = (json['html_url'] as String? ?? '').trim();
      final body = (json['body'] as String? ?? '').trim();

      String? apkUrl;
      final assets = json['assets'];
      if (assets is List) {
        for (final asset in assets) {
          if (asset is! Map<String, dynamic>) continue;
          final name = (asset['name'] as String? ?? '').toLowerCase();
          final dl = (asset['browser_download_url'] as String? ?? '').trim();
          if (name.endsWith('.apk') && dl.isNotEmpty) {
            // Prefer universal or arm64 release APK
            apkUrl ??= dl;
            if (name.contains('arm64') || name.contains('universal')) {
              apkUrl = dl;
              break;
            }
          }
        }
      }

      return ReleaseManifest(
        version: ver.toString(),
        releaseNotes: body.isNotEmpty ? body : '例行体验与稳定性优化',
        releasePageUrl: htmlUrl,
        androidUrl: apkUrl,
      );
    }

    // Format B: Static version.json
    final rawVersion = (json['version'] as String? ?? '').trim();
    final ver = SemVer.tryParse(rawVersion);
    if (ver == null) return null;
    final minRaw = (json['min_supported_version'] as String? ?? '').trim();
    final minVer = minRaw.isNotEmpty ? SemVer.tryParse(minRaw)?.toString() : null;

    return ReleaseManifest(
      version: ver.toString(),
      minSupportedVersion: minVer,
      releaseNotes:
          (json['notes'] as String? ?? '').trim().isNotEmpty
              ? (json['notes'] as String).trim()
              : '例行体验与稳定性优化',
      releasePageUrl: (json['release_url'] as String? ??
              json['web_url'] as String? ??
              '')
          .trim(),
      androidUrl: (json['android_url'] as String?)?.trim(),
      iosUrl: (json['ios_url'] as String?)?.trim(),
      sha256: (json['sha256'] as String?)?.trim(),
    );
  }
}

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.currentVersion,
    required this.status,
    this.manifest,
  });

  final String currentVersion;
  final UpdateStatus status;
  final ReleaseManifest? manifest;

  bool get hasActionableUpdate =>
      status == UpdateStatus.available ||
      status == UpdateStatus.recommendedUpgrade;
}

class UpdateFetchException implements Exception {
  const UpdateFetchException(this.reason, [this.detail]);

  final String reason;
  final String? detail;

  @override
  String toString() =>
      detail != null ? 'UpdateFetchException($reason: $detail)' : reason;
}

typedef RawHttpGet = Future<({int statusCode, String body})> Function(
  String url,
  Map<String, String> headers,
);

class AppUpdateService {
  const AppUpdateService._();

  static const MethodChannel _nativeHttpChannel =
      MethodChannel('com.worthly.worthly/native_http');

  static const String defaultFeedUrl =
      'https://api.github.com/repos/usotsukisa/worthly/releases/latest';

  static const String fastlyMirrorFeedUrl =
      'https://fastly.jsdelivr.net/gh/usotsukisa/worthly@release-meta/version.json';

  static const String jsdelivrMirrorFeedUrl =
      'https://cdn.jsdelivr.net/gh/usotsukisa/worthly@release-meta/version.json';

  static const String fallbackFeedUrl =
      'https://github.com/usotsukisa/worthly/releases/latest/download/version.json';

  static const String defaultReleasePageUrl =
      'https://github.com/usotsukisa/worthly/releases/latest';

  static const List<String> defaultMirrorUrls = [
    defaultFeedUrl,
    fastlyMirrorFeedUrl,
    jsdelivrMirrorFeedUrl,
    fallbackFeedUrl,
  ];

  static const Duration autoCheckInterval = Duration(hours: 24);

  static bool shouldAutoCheck(int? lastCheckedAtMs, {DateTime? now}) {
    if (lastCheckedAtMs == null || lastCheckedAtMs <= 0) return true;
    final ref = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return (ref - lastCheckedAtMs) >= autoCheckInterval.inMilliseconds;
  }

  static UpdateStatus evaluate({
    required String currentVersion,
    required ReleaseManifest manifest,
    String ignoredVersion = '',
  }) {
    final cur = SemVer.tryParse(currentVersion);
    final remote = SemVer.tryParse(manifest.version);
    if (cur == null || remote == null) return UpdateStatus.upToDate;
    if (remote.compareTo(cur) <= 0) return UpdateStatus.upToDate;

    if (manifest.minSupportedVersion != null) {
      final minVer = SemVer.tryParse(manifest.minSupportedVersion!);
      if (minVer != null && cur.compareTo(minVer) < 0) {
        return UpdateStatus.recommendedUpgrade;
      }
    }

    final ignored = SemVer.tryParse(ignoredVersion);
    if (ignored != null && ignored.compareTo(remote) == 0) {
      return UpdateStatus.ignored;
    }

    return UpdateStatus.available;
  }

  static Future<ReleaseManifest?> fetchLatestManifest(
    String feedUrl, {
    HttpClient? httpClient,
    RawHttpGet? httpGet,
  }) async {
    final trimmed = feedUrl.trim();
    final isDefault = trimmed.isEmpty || trimmed == defaultFeedUrl;

    if (!isDefault) {
      try {
        return await _fetchSingleUrl(
          trimmed,
          httpClient: httpClient,
          httpGet: httpGet,
        );
      } catch (e) {
        if (e is UpdateFetchException) rethrow;
        throw UpdateFetchException(classifyError(e), e.toString());
      }
    }

    return _raceMirrors(
      defaultMirrorUrls,
      httpClient: httpClient,
      httpGet: httpGet,
    );
  }

  /// Races all mirrors concurrently and returns the FIRST valid ReleaseManifest.
  /// If a mirror returns 404 (not yet published) while another succeeds, the
  /// valid manifest wins. Throws [UpdateFetchException] only if all mirrors fail.
  static Future<ReleaseManifest?> _raceMirrors(
    List<String> urls, {
    HttpClient? httpClient,
    RawHttpGet? httpGet,
  }) async {
    final completer = Completer<ReleaseManifest?>();
    var remaining = urls.length;
    var sawNotFound = false;

    for (final url in urls) {
      unawaited(
        _fetchSingleUrl(url, httpClient: httpClient, httpGet: httpGet).then(
          (manifest) {
            if (manifest != null) {
              if (!completer.isCompleted) completer.complete(manifest);
              return;
            }
            sawNotFound = true;
            remaining--;
            if (remaining == 0 && !completer.isCompleted) {
              completer.complete(null);
            }
          },
          onError: (Object error, StackTrace _) {
            remaining--;
            if (remaining == 0 && !completer.isCompleted) {
              if (sawNotFound) {
                completer.complete(null);
              } else {
                completer.completeError(
                  UpdateFetchException(classifyError(error), error.toString()),
                );
              }
            }
          },
        ),
      );
    }

    return completer.future;
  }

  static Future<ReleaseManifest?> _fetchSingleUrl(
    String url, {
    HttpClient? httpClient,
    RawHttpGet? httpGet,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      throw const UpdateFetchException('更新源地址无效');
    }

    final headers = <String, String>{
      'Accept': uri.host == 'api.github.com'
          ? 'application/vnd.github+json'
          : 'application/json, */*',
      'User-Agent': 'Worthly-App',
    };

    final ({int statusCode, String body}) response;
    if (httpGet != null) {
      response = await httpGet(url, headers);
    } else if (httpClient == null &&
        !Platform.environment.containsKey('FLUTTER_TEST') &&
        Platform.isAndroid) {
      response = await _nativeAndroidGet(url, headers);
    } else {
      response = await _dartHttpGet(uri, headers, httpClient: httpClient);
    }

    if (response.statusCode == 404) return null;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) return null;
    return ReleaseManifest.tryParseJson(decoded);
  }

  static Future<({int statusCode, String body})> _nativeAndroidGet(
    String url,
    Map<String, String> headers,
  ) async {
    try {
      final raw = await _nativeHttpChannel
          .invokeMapMethod<String, dynamic>('get', {
            'url': url,
            'headers': headers,
          })
          .timeout(const Duration(seconds: 10));
      if (raw == null) {
        throw const HttpException('Empty native HTTP response');
      }
      return (
        statusCode: (raw['statusCode'] as num?)?.toInt() ?? 0,
        body: (raw['body'] as String?) ?? '',
      );
    } on MissingPluginException {
      return _dartHttpGet(Uri.parse(url), headers);
    }
  }

  static Future<({int statusCode, String body})> _dartHttpGet(
    Uri uri,
    Map<String, String> headers, {
    HttpClient? httpClient,
  }) async {
    final client = httpClient ?? HttpClient();
    client.connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 10));
      headers.forEach((k, v) => req.headers.set(k, v));
      final res = await req.close().timeout(const Duration(seconds: 10));
      final body = await res.transform(utf8.decoder).join();
      return (statusCode: res.statusCode, body: body);
    } finally {
      if (httpClient == null) client.close();
    }
  }

  static String classifyError(Object error) {
    final msg = error.toString().toLowerCase();
    if (error is TimeoutException || msg.contains('timeout') || msg.contains('timed out')) {
      return '连接超时';
    }
    if (msg.contains('unknownhost') || msg.contains('failed host lookup') || msg.contains('nodename')) {
      return '域名解析失败';
    }
    if (msg.contains('ssl') || msg.contains('tls') || msg.contains('handshake') || msg.contains('certificate')) {
      return '安全连接中断';
    }
    if (msg.contains('permission denied') || msg.contains('eacces') || msg.contains('eperm')) {
      return '系统限制了应用联网';
    }
    if (msg.contains('http 403')) {
      return '接口访问受限';
    }
    final httpMatch = RegExp(r'http\s+(\d{3})').firstMatch(msg);
    if (httpMatch != null) {
      return '服务返回 ${httpMatch.group(1)}';
    }
    return '网络不可达';
  }
}
