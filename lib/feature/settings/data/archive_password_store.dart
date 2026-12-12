import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Passwords protecting offline export archives.
///
/// * Claims APK `SettingsActivity`: "ZIP password" for
///   `Claims_<admin>_<date>.zip` (stored salted/encrypted in preferences).
/// * Policies APKs `Settings.html`: "RAR password" for the enrolment XML
///   export.
///
/// Both screens offer "Save" (non-empty password) and "Set the default
/// password" (the build-time default). Flutter keeps the value in secure
/// storage instead of AES-in-SharedPreferences. It survives logout, like
/// the APK preference.
enum ArchivePasswordKind {
  claimsZip(
    storageKey: 'settings.claimsZipPassword',
    defaultPassword: String.fromEnvironment('CLAIMS_ARCHIVE_PASSWORD'),
  ),
  policiesRar(
    storageKey: 'settings.policiesRarPassword',
    defaultPassword: String.fromEnvironment('POLICIES_ARCHIVE_PASSWORD'),
  );

  const ArchivePasswordKind({
    required this.storageKey,
    required this.defaultPassword,
  });

  final String storageKey;
  final String defaultPassword;
}

final archivePasswordStoreProvider = Provider<ArchivePasswordStore>(
  (ref) => ArchivePasswordStore(const FlutterSecureStorage()),
);

/// Current export password (saved value, else build default). Claims and
/// policies exporters read this instead of the build constant.
final archivePasswordProvider = FutureProvider.autoDispose
    .family<String, ArchivePasswordKind>(
      (ref, kind) => ref.watch(archivePasswordStoreProvider).read(kind),
    );

class ArchivePasswordStore {
  ArchivePasswordStore(this._storage);

  final FlutterSecureStorage _storage;

  Future<String> read(ArchivePasswordKind kind) async {
    final saved = await _storage.read(key: kind.storageKey);
    return saved == null || saved.isEmpty ? kind.defaultPassword : saved;
  }

  Future<bool> hasCustomPassword(ArchivePasswordKind kind) async =>
      (await _storage.read(key: kind.storageKey))?.isNotEmpty == true;

  /// APK: "ZIP/RAR password required" when empty.
  Future<void> save(ArchivePasswordKind kind, String password) async {
    if (password.isEmpty) {
      throw const FormatException('Password required');
    }
    await _storage.write(key: kind.storageKey, value: password);
  }

  /// APK "Set the default password".
  Future<void> resetToDefault(ArchivePasswordKind kind) =>
      _storage.delete(key: kind.storageKey);
}
