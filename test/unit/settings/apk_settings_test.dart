import 'dart:io';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/feature/settings/data/app_log_store.dart';
import 'package:openimis_claim_policy_app/feature/settings/data/app_update_repository.dart';
import 'package:openimis_claim_policy_app/feature/settings/data/archive_password_store.dart';

void main() {
  group('archive passwords (Claims ZIP / Policies RAR)', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('save, read and reset to the build default', () async {
      final store = ArchivePasswordStore(const FlutterSecureStorage());
      const kind = ArchivePasswordKind.claimsZip;
      expect(await store.read(kind), kind.defaultPassword);
      expect(await store.hasCustomPassword(kind), isFalse);

      await store.save(kind, 's3cret ');
      expect(await store.read(kind), 's3cret ');
      expect(
        await store.read(ArchivePasswordKind.policiesRar),
        ArchivePasswordKind.policiesRar.defaultPassword,
      );

      await store.resetToDefault(kind);
      expect(await store.read(kind), kind.defaultPassword);
    });

    test('an empty password is refused', () {
      final store = ArchivePasswordStore(const FlutterSecureStorage());
      expect(
        store.save(ArchivePasswordKind.policiesRar, ''),
        throwsFormatException,
      );
    });
  });

  test('log files are zipped for export and cleared', () async {
    final directory = await Directory.systemTemp.createTemp('logs_test');
    addTearDown(() => directory.delete(recursive: true));
    final store = AppLogStore.forDirectory(directory);
    await store.append('first', at: DateTime(2026, 11, 24, 8));
    await store.append('second', at: DateTime(2026, 11, 25, 9));
    expect((await store.logFiles()).length, 2);

    final zip = await store.exportZip();
    final archive = ZipDecoder().decodeBytes(await zip.readAsBytes());
    expect(archive.files.map((file) => file.name), [
      'log_2026-11-24.txt',
      'log_2026-11-25.txt',
    ]);

    await store.clear();
    expect(await store.logFiles(), isEmpty);
  });

  group('check update', () {
    AppUpdateRepository repository(List<Object?> releases, {String tag = ''}) {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response(requestOptions: options, statusCode: 200, data: releases),
          ),
        ),
      );
      return AppUpdateRepository(
        dio,
        currentVersion: () async => '2.4.5',
        releasesUrl: 'https://example.invalid/releases',
        releaseTag: tag,
      );
    }

    test('newest published release with another version is offered', () async {
      final info = await repository([
        {
          'tag_name': 'csu-2.5.0-rc',
          'name': 'csu-2.5.0-rc',
          'prerelease': true,
        },
        {
          'tag_name': 'csu-2.4.6',
          'name': 'csu-2.4.6',
          'html_url': 'https://example.invalid/r/2.4.6',
        },
      ]).check();
      expect(info.updateAvailable, isTrue);
      expect(info.latestVersion, '2.4.6');
      expect(info.downloadUrl, 'https://example.invalid/r/2.4.6');
    });

    test('same version, or configured tag missing, means no update', () async {
      expect(
        (await repository([
          {'tag_name': 'v2.4.5', 'name': 'v2.4.5'},
        ]).check()).updateAvailable,
        isFalse,
      );
      expect(
        (await repository([
          {'tag_name': 'v9', 'name': '9.0.0'},
        ], tag: 'csu-release').check()).updateAvailable,
        isFalse,
      );
    });

    test('configured tag compares its release name (APK rule)', () async {
      final info = await repository([
        {'tag_name': 'csu-release', 'name': '2.4.7'},
        {'tag_name': 'other', 'name': '3.0.0'},
      ], tag: 'csu-release').check();
      expect(info.latestVersion, '2.4.7');
    });
  });
}
