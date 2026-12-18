import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'secure_storage_service.g.dart';

/// Secure storage service for handling sensitive data
/// Uses platform-specific secure storage:
/// - Android: EncryptedSharedPreferences with AES encryption
/// - iOS: Keychain
class SecureStorageService {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      // Using default secure settings (AES encryption)
    ),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  // Auth token keys
  static const String _authTokenKey = 'auth_token';
  static const String _refreshTokenKey = 'refresh_token';
  static const String _usernameKey = 'username';
  static const String _emailKey = 'email';
  static const String _claimAdminCodeKey = 'claim_admin_code';
  static const String _claimAdminNameKey = 'claim_admin_name';
  static const String _healthFacilityCodeKey = 'health_facility_code';
  static const String _healthFacilityNameKey = 'health_facility_name';
  static const String _claimAdminUserKey = 'claim_admin_user';
  static const String _enrolmentOfficerCodeKey = 'enrolment_officer_code';
  static const String _biometricEnabledKey = 'biometric_enabled';
  static const String _biometricSetupOfferedKey = 'biometric_setup_offered';
  static const String _sessionActiveKey = 'session_active';
  static const String _biometricUsernameKey = 'biometric_username';
  static const String _biometricPasswordKey = 'biometric_password';

  /// Display currency (`currencyProvider`), a device setting.
  static const String _displayCurrencyKey = 'display_currency';

  /// Survive a session reset (expired token): the device owner's biometric
  /// choice, display currency and Claim Admin set-up (APK: the Claim Admin
  /// code and its catalogue stay on the device until changed).
  static const Set<String> _deviceKeys = {
    _claimAdminCodeKey,
    _claimAdminNameKey,
    _healthFacilityCodeKey,
    _healthFacilityNameKey,
    _claimAdminUserKey,
    _biometricEnabledKey,
    _biometricSetupOfferedKey,
    _biometricUsernameKey,
    _biometricPasswordKey,
    _displayCurrencyKey,
  };

  /// Save authentication token
  Future<void> saveAuthToken(String token) async {
    await _storage.write(key: _authTokenKey, value: token);
  }

  /// Get authentication token
  Future<String?> getAuthToken() async {
    return await _storage.read(key: _authTokenKey);
  }

  /// Delete authentication token
  Future<void> deleteAuthToken() async {
    await _storage.delete(key: _authTokenKey);
  }

  /// Save refresh token
  Future<void> saveRefreshToken(String token) async {
    await _storage.write(key: _refreshTokenKey, value: token);
  }

  /// Get refresh token
  Future<String?> getRefreshToken() async {
    return await _storage.read(key: _refreshTokenKey);
  }

  /// Delete refresh token
  Future<void> deleteRefreshToken() async {
    await _storage.delete(key: _refreshTokenKey);
  }

  /// Save user credentials
  Future<void> saveUserCredentials({
    required String username,
    String? email,
  }) async {
    await _storage.write(key: _usernameKey, value: username);
    if (email != null) {
      await _storage.write(key: _emailKey, value: email);
    }
  }

  /// Get username
  Future<String?> getUsername() async {
    return await _storage.read(key: _usernameKey);
  }

  /// Get email
  Future<String?> getEmail() async {
    return await _storage.read(key: _emailKey);
  }

  Future<void> saveClaimAdministrator({
    required String code,
    required String name,
    required String healthFacilityCode,
    required String healthFacilityName,
    String? username,
  }) async {
    if (username != null) {
      await _storage.write(key: _claimAdminUserKey, value: username);
    }
    await _storage.write(key: _claimAdminCodeKey, value: code);
    await _storage.write(key: _claimAdminNameKey, value: name);
    await _storage.write(
      key: _healthFacilityCodeKey,
      value: healthFacilityCode,
    );
    await _storage.write(
      key: _healthFacilityNameKey,
      value: healthFacilityName,
    );
  }

  Future<String?> getClaimAdminCode() => _storage.read(key: _claimAdminCodeKey);
  Future<String?> getClaimAdminName() => _storage.read(key: _claimAdminNameKey);
  Future<String?> getHealthFacilityCode() =>
      _storage.read(key: _healthFacilityCodeKey);
  Future<String?> getHealthFacilityName() =>
      _storage.read(key: _healthFacilityNameKey);

  /// Login user that configured the saved Claim Admin.
  Future<String?> getClaimAdminUser() => _storage.read(key: _claimAdminUserKey);

  Future<void> clearClaimAdministrator() async {
    await Future.wait([
      _storage.delete(key: _claimAdminCodeKey),
      _storage.delete(key: _claimAdminNameKey),
      _storage.delete(key: _healthFacilityCodeKey),
      _storage.delete(key: _healthFacilityNameKey),
      _storage.delete(key: _claimAdminUserKey),
    ]);
  }

  Future<void> saveEnrolmentOfficerCode(String code) =>
      _storage.write(key: _enrolmentOfficerCodeKey, value: code);

  Future<String?> getEnrolmentOfficerCode() =>
      _storage.read(key: _enrolmentOfficerCodeKey);

  Future<void> deleteEnrolmentOfficerCode() =>
      _storage.delete(key: _enrolmentOfficerCodeKey);

  Future<void> setBiometricEnabled(bool enabled) =>
      _storage.write(key: _biometricEnabledKey, value: enabled.toString());

  Future<bool> isBiometricEnabled() async =>
      await _storage.read(key: _biometricEnabledKey) == 'true';

  Future<void> setBiometricSetupOffered(bool offered) =>
      _storage.write(key: _biometricSetupOfferedKey, value: offered.toString());

  Future<bool> wasBiometricSetupOffered() async =>
      await _storage.read(key: _biometricSetupOfferedKey) == 'true';

  Future<void> setSessionActive(bool active) =>
      _storage.write(key: _sessionActiveKey, value: active.toString());

  /// Active sessions resume automatically after an ordinary app restart.
  /// A missing marker is treated as active for users upgrading from older builds.
  Future<bool> isSessionActive() async {
    if (!await hasSavedCredentials()) return false;
    final value = await _storage.read(key: _sessionActiveKey);
    return value == null || value == 'true';
  }

  /// Clear all stored data
  Future<void> clearAll() async {
    await _storage.deleteAll();
  }

  /// Removes the session (token, user, Claim Admin) but keeps the biometric
  /// login choice, its credentials and the display currency, so an expired
  /// token does not reset them.
  Future<void> clearSession() async {
    final keys = (await _storage.readAll()).keys.toList();
    for (final key in keys) {
      if (!_deviceKeys.contains(key)) await _storage.delete(key: key);
    }
  }

  /// Credentials used to sign in again after a biometric check, so a fresh
  /// token is requested instead of reusing an expired one.
  Future<void> saveBiometricCredentials({
    required String username,
    required String password,
  }) async {
    await _storage.write(key: _biometricUsernameKey, value: username);
    await _storage.write(key: _biometricPasswordKey, value: password);
  }

  Future<({String username, String password})?>
  getBiometricCredentials() async {
    final username = await _storage.read(key: _biometricUsernameKey);
    final password = await _storage.read(key: _biometricPasswordKey);
    if (username == null || username.isEmpty || password == null) return null;
    return (username: username, password: password);
  }

  Future<void> deleteBiometricCredentials() async {
    await _storage.delete(key: _biometricUsernameKey);
    await _storage.delete(key: _biometricPasswordKey);
  }

  /// Credentials may remain after logout only to support explicit biometric login.
  Future<bool> hasSavedCredentials() async {
    final token = await getAuthToken();
    return token != null && token.isNotEmpty;
  }

  Future<bool> isLoggedIn() => isSessionActive();
}

/// Provider for SecureStorageService
@riverpod
SecureStorageService secureStorageService(Ref ref) {
  return SecureStorageService();
}
