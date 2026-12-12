import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/data/remote/json_read.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// "Check update" of the Claims and Policies APKs (`CheckAppUpdate`):
/// read the GitHub releases list, take the configured release tag (or, when
/// none is configured, the newest published release) and offer a download
/// when its name differs from the installed version.
///
/// This is an app-distribution endpoint, not an openIMIS API, so it lives
/// here and uses its own unauthenticated client.
abstract final class AppUpdateConfig {
  static const releasesUrl = String.fromEnvironment(
    'UPDATE_RELEASES_URL',
    defaultValue:
        'https://api.github.com/repos/sunilparajuli/openimis_claim_policy_app/releases',
  );

  /// APK `R.string.release_tag`; empty = newest release.
  static const releaseTag = String.fromEnvironment('UPDATE_RELEASE_TAG');
}

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    this.latestVersion,
    this.downloadUrl,
  });

  final String currentVersion;

  /// Null when no update is available.
  final String? latestVersion;
  final String? downloadUrl;

  bool get updateAvailable => latestVersion != null;
}

final appUpdateRepositoryProvider = Provider<AppUpdateRepository>(
  (ref) => AppUpdateRepository(Dio()),
);

class AppUpdateRepository {
  AppUpdateRepository(
    this._dio, {
    Future<String> Function()? currentVersion,
    this.releasesUrl = AppUpdateConfig.releasesUrl,
    this.releaseTag = AppUpdateConfig.releaseTag,
  }) : _currentVersion =
           currentVersion ??
           (() async => (await PackageInfo.fromPlatform()).version);

  final Dio _dio;
  final Future<String> Function() _currentVersion;
  final String releasesUrl;
  final String releaseTag;

  Future<AppUpdateInfo> check() async {
    final current = await _currentVersion();
    final response = await _dio.get<Object?>(
      releasesUrl,
      options: Options(
        headers: const {'Accept': 'application/vnd.github.v3+json'},
      ),
    );
    final releases = jsonMapList(
      response.data,
    ).where((release) => !jsonBool(release['draft'])).toList(growable: false);
    final release = releaseTag.isEmpty
        ? releases.where((r) => !jsonBool(r['prerelease'])).firstOrNull
        : releases
              .where((r) => jsonString(r['tag_name']) == releaseTag)
              .firstOrNull;
    if (release == null) return AppUpdateInfo(currentVersion: current);

    final name =
        jsonString(release['name']) ?? jsonString(release['tag_name']) ?? '';
    final latest = normalizeVersion(name);
    if (latest.isEmpty || latest == normalizeVersion(current)) {
      return AppUpdateInfo(currentVersion: current);
    }
    return AppUpdateInfo(
      currentVersion: current,
      latestVersion: latest,
      downloadUrl: jsonString(release['html_url']),
    );
  }

  /// `v2.4.5`, `csu-2.4.5` and `2.4.5` compare equal.
  static String normalizeVersion(String value) =>
      value.trim().replaceFirst(RegExp(r'^(csu-|v)', caseSensitive: false), '');
}
