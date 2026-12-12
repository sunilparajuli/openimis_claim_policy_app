import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// On-device log files, as in the Policies APK debug `tools/Log`:
/// `<cache>/logs/log_<date>.txt`, exported as one ZIP through the share
/// sheet ("Export logs") or deleted ("Clear logs").
///
/// The shipped APKs are debug builds with `LOGGING_ENABLED = true`; build
/// with `--dart-define=LOGGING_ENABLED=false` to hide the Settings section.
class AppLogStore {
  AppLogStore._({Future<Directory> Function()? directory})
    : _directory = directory ?? getTemporaryDirectory;

  @visibleForTesting
  factory AppLogStore.forDirectory(Directory directory) =>
      AppLogStore._(directory: () async => directory);

  static final instance = AppLogStore._();

  static const enabled = bool.fromEnvironment(
    'LOGGING_ENABLED',
    defaultValue: true,
  );
  static const filePrefix = 'log_';
  static const exportFileName = 'logs_export.zip';

  final Future<Directory> Function() _directory;
  Future<void> _pending = Future.value();
  bool _installed = false;

  /// Mirrors every `debugPrint` line into today's log file.
  void install() {
    if (!enabled || _installed) return;
    _installed = true;
    final original = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      original(message, wrapWidth: wrapWidth);
      if (message != null) append(message);
    };
  }

  Future<Directory> _logsDirectory() async {
    final directory = Directory('${(await _directory()).path}/logs');
    await directory.create(recursive: true);
    return directory;
  }

  /// Appends one line; writes are serialized and never throw.
  Future<void> append(String message, {DateTime? at}) {
    final time = at ?? DateTime.now();
    return _pending = _pending.then((_) async {
      try {
        final directory = await _logsDirectory();
        final day = time.toIso8601String().substring(0, 10);
        await File('${directory.path}/$filePrefix$day.txt').writeAsString(
          '${time.toIso8601String()} $message\n',
          mode: FileMode.append,
          flush: true,
        );
      } catch (_) {
        // Logging must never break the app.
      }
    });
  }

  Future<List<File>> logFiles() async {
    await _pending;
    final directory = await _logsDirectory();
    final files =
        directory
            .listSync()
            .whereType<File>()
            .where((file) => file.uri.pathSegments.last.startsWith(filePrefix))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    return files;
  }

  /// APK `Log.zipLogFiles`: all log files in `logs/logs_export.zip`.
  Future<File> exportZip() async {
    final archive = Archive();
    for (final file in await logFiles()) {
      archive.addFile(
        ArchiveFile.bytes(file.uri.pathSegments.last, await file.readAsBytes()),
      );
    }
    final directory = await _logsDirectory();
    final target = File('${directory.path}/$exportFileName');
    await target.writeAsBytes(ZipEncoder().encode(archive), flush: true);
    return target;
  }

  /// APK `Log.deleteLogFiles`.
  Future<void> clear() async {
    for (final file in await logFiles()) {
      await file.delete();
    }
  }
}
