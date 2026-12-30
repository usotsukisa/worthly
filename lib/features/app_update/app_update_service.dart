import 'dart:convert';
import 'dart:io';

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

class AppUpdateService {
  const AppUpdateService._();

  static const String defaultFeedUrl =
      'https://api.github.com/repos/usotsukisa/worthly/releases/latest';

  static const String fallbackFeedUrl =
      'https://github.com/usotsukisa/worthly/releases/latest/download/version.json';

  static const String defaultReleasePageUrl =
      'https://github.com/usotsukisa/worthly/releases/latest';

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
  }) async {
    final trimmed = feedUrl.trim();
    final primaryUrl = trimmed.isNotEmpty ? trimmed : defaultFeedUrl;
    final useFallback = trimmed.isEmpty || trimmed == defaultFeedUrl;

    try {
      return await _fetchSingleUrl(primaryUrl, httpClient: httpClient);
    } catch (primaryError) {
      if (!useFallback) rethrow;
      // Fallback to static version.json (bypasses api.github.com 60/hr anonymous limit)
      try {
        return await _fetchSingleUrl(fallbackFeedUrl, httpClient: httpClient);
      } catch (_) {
        rethrow;
      }
    }
  }

  static Future<ReleaseManifest?> _fetchSingleUrl(
    String url, {
    HttpClient? httpClient,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      throw const FormatException('更新源地址无效');
    }

    final client = httpClient ?? HttpClient();
    client.connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 12));
      if (uri.host == 'api.github.com') {
        req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      } else {
        req.headers.set(HttpHeaders.acceptHeader, 'application/json, */*');
      }
      req.headers.set(HttpHeaders.userAgentHeader, 'Worthly-App');
      final res = await req.close().timeout(const Duration(seconds: 12));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 404) return null;
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      return ReleaseManifest.tryParseJson(decoded);
    } finally {
      if (httpClient == null) client.close();
    }
  }
}
