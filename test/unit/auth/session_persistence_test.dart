import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/data/local/secure_storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SecureStorageService storage;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    storage = SecureStorageService();
  });

  test('an active secure session persists across app reloads', () async {
    await storage.saveAuthToken('access-token');
    await storage.saveUserCredentials(username: 'claim-admin');
    await storage.setSessionActive(true);

    final reloadedStorage = SecureStorageService();

    expect(await reloadedStorage.isLoggedIn(), isTrue);
    expect(await reloadedStorage.getUsername(), 'claim-admin');
  });

  test(
    'biometric logout retains credentials without restoring session',
    () async {
      await storage.saveAuthToken('access-token');
      await storage.saveUserCredentials(username: 'claim-admin');
      await storage.setSessionActive(false);

      final reloadedStorage = SecureStorageService();

      expect(await reloadedStorage.hasSavedCredentials(), isTrue);
      expect(await reloadedStorage.isLoggedIn(), isFalse);
    },
  );

  test(
    'an expired session keeps the biometric login choice and credentials',
    () async {
      await storage.saveAuthToken('expired-token');
      await storage.saveUserCredentials(username: 'tinker');
      await storage.setSessionActive(true);
      await storage.setBiometricEnabled(true);
      await storage.saveBiometricCredentials(
        username: 'tinker',
        password: 'secret',
      );

      await const FlutterSecureStorage().write(
        key: 'display_currency',
        value: 'XAF',
      );

      await storage.clearSession();

      final reloadedStorage = SecureStorageService();
      expect(await reloadedStorage.isLoggedIn(), isFalse);
      expect(await reloadedStorage.getAuthToken(), isNull);
      expect(await reloadedStorage.getUsername(), isNull);
      expect(await reloadedStorage.isBiometricEnabled(), isTrue);
      final credentials = await reloadedStorage.getBiometricCredentials();
      expect(credentials?.username, 'tinker');
      expect(credentials?.password, 'secret');
      expect(
        await const FlutterSecureStorage().read(key: 'display_currency'),
        'XAF',
      );
    },
  );

  test('a full logout removes the biometric credentials', () async {
    await storage.setBiometricEnabled(true);
    await storage.saveBiometricCredentials(
      username: 'tinker',
      password: 'secret',
    );

    await storage.clearAll();

    expect(await storage.isBiometricEnabled(), isFalse);
    expect(await storage.getBiometricCredentials(), isNull);
  });

  test(
    'the Claim Admin set-up survives session expiry for the same user only',
    () async {
      await storage.saveAuthToken('token');
      await storage.saveUserCredentials(username: 'tinker');
      await storage.saveClaimAdministrator(
        code: 'TINKER',
        name: 'Tinker',
        healthFacilityCode: 'HF1',
        healthFacilityName: 'Facility',
        username: 'tinker',
      );

      await storage.clearSession();

      expect(await storage.getAuthToken(), isNull);
      expect(await storage.getClaimAdminCode(), 'TINKER');
      expect(await storage.getClaimAdminUser(), 'tinker');

      await storage.clearAll();
      expect(await storage.getClaimAdminCode(), isNull);
    },
  );

  test('older stored sessions remain compatible after upgrade', () async {
    await storage.saveAuthToken('legacy-access-token');

    expect(await storage.isLoggedIn(), isTrue);
  });
}
