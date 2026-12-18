import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:openimis_claim_policy_app/data/local/secure_storage_service.dart';

part 'user_session_provider.g.dart';

/// User session state with secure storage support
class UserSession {
  final String? username;
  final String? email;
  final bool isGuest;
  final String loginMethod; // 'email', 'google', 'guest'
  final String? token; // JWT token for authenticated users
  final String? claimAdminCode;
  final String? claimAdminName;
  final String? healthFacilityCode;
  final String? healthFacilityName;
  final String? enrolmentOfficerCode;

  const UserSession({
    this.username,
    this.email,
    this.isGuest = false,
    this.loginMethod = 'guest',
    this.token,
    this.claimAdminCode,
    this.claimAdminName,
    this.healthFacilityCode,
    this.healthFacilityName,
    this.enrolmentOfficerCode,
  });

  UserSession copyWith({
    String? username,
    String? email,
    bool? isGuest,
    String? loginMethod,
    String? token,
    String? claimAdminCode,
    String? claimAdminName,
    String? healthFacilityCode,
    String? healthFacilityName,
    String? enrolmentOfficerCode,
  }) {
    return UserSession(
      username: username ?? this.username,
      email: email ?? this.email,
      isGuest: isGuest ?? this.isGuest,
      loginMethod: loginMethod ?? this.loginMethod,
      token: token ?? this.token,
      claimAdminCode: claimAdminCode ?? this.claimAdminCode,
      claimAdminName: claimAdminName ?? this.claimAdminName,
      healthFacilityCode: healthFacilityCode ?? this.healthFacilityCode,
      healthFacilityName: healthFacilityName ?? this.healthFacilityName,
      enrolmentOfficerCode: enrolmentOfficerCode ?? this.enrolmentOfficerCode,
    );
  }

  bool get isAuthenticated => !isGuest && token != null;
}

/// User session notifier with secure storage persistence
@Riverpod(keepAlive: true)
class UserSessionNotifier extends _$UserSessionNotifier {
  late final SecureStorageService _storage;

  @override
  Future<UserSession?> build() async {
    _storage = ref.read(secureStorageServiceProvider);

    // Try to restore session from secure storage on app start
    final isLoggedIn = await _storage.isLoggedIn();
    if (isLoggedIn) {
      final username = await _storage.getUsername();
      final email = await _storage.getEmail();
      final token = await _storage.getAuthToken();
      final claimAdminCode = await _storage.getClaimAdminCode();
      final claimAdminName = await _storage.getClaimAdminName();
      final healthFacilityCode = await _storage.getHealthFacilityCode();
      final healthFacilityName = await _storage.getHealthFacilityName();
      var enrolmentOfficerCode = await _storage.getEnrolmentOfficerCode();

      // Older builds incorrectly used the login username (for example,
      // "Admin") as an enrolment officer code. They are separate identities.
      if (enrolmentOfficerCode == username) {
        await _storage.deleteEnrolmentOfficerCode();
        enrolmentOfficerCode = null;
      }

      if (username != null) {
        return UserSession(
          username: username,
          email: email,
          isGuest: false,
          loginMethod: 'email',
          token: token,
          claimAdminCode: claimAdminCode,
          claimAdminName: claimAdminName,
          healthFacilityCode: healthFacilityCode,
          healthFacilityName: healthFacilityName,
          enrolmentOfficerCode: enrolmentOfficerCode,
        );
      }
    }

    return null;
  }

  Future<void> configureClaimAdministrator({
    required String code,
    required String name,
    required String healthFacilityCode,
    required String healthFacilityName,
  }) async {
    final current = state.value;
    if (current == null) return;
    await _storage.saveClaimAdministrator(
      code: code,
      name: name,
      healthFacilityCode: healthFacilityCode,
      healthFacilityName: healthFacilityName,
      username: current.username,
    );
    state = AsyncData(
      current.copyWith(
        claimAdminCode: code,
        claimAdminName: name,
        healthFacilityCode: healthFacilityCode,
        healthFacilityName: healthFacilityName,
      ),
    );
  }

  /// Stores the enrolment officer code validated by the Policies workflow
  /// (APK `ShowEnrolmentOfficerDialog`); reports send it as `officerCode`.
  Future<void> configureEnrolmentOfficer(String code) async {
    final current = state.value;
    if (current == null) return;
    await _storage.saveEnrolmentOfficerCode(code);
    state = AsyncData(current.copyWith(enrolmentOfficerCode: code));
  }

  Future<void> clearClaimAdministrator() async {
    final current = state.value;
    if (current == null) return;
    await _storage.clearClaimAdministrator();
    state = AsyncData(
      UserSession(
        username: current.username,
        email: current.email,
        isGuest: current.isGuest,
        loginMethod: current.loginMethod,
        token: current.token,
        enrolmentOfficerCode: current.enrolmentOfficerCode,
      ),
    );
  }

  /// Login with credentials and save to secure storage
  Future<void> login({
    required String username,
    String? email,
    required String loginMethod,
    String? token,
  }) async {
    final isGuest = loginMethod == 'guest';
    final claimAdmin = isGuest
        ? null
        : await _savedClaimAdministrator(username);
    final session = UserSession(
      username: username,
      email: email,
      isGuest: isGuest,
      loginMethod: loginMethod,
      token: token,
      claimAdminCode: claimAdmin?.code,
      claimAdminName: claimAdmin?.name,
      healthFacilityCode: claimAdmin?.healthFacilityCode,
      healthFacilityName: claimAdmin?.healthFacilityName,
      enrolmentOfficerCode: null,
    );

    // Save to secure storage if not a guest
    if (!session.isGuest && token != null) {
      await _storage.saveAuthToken(token);
      await _storage.saveUserCredentials(username: username, email: email);
      await _storage.setSessionActive(true);
    }

    state = AsyncData(session);
  }

  /// The Claim Admin saved on this device, kept across logins of the same
  /// user so Claims opens from the saved catalogue instead of downloading it
  /// again. A different user starts without one.
  Future<
    ({
      String code,
      String? name,
      String? healthFacilityCode,
      String? healthFacilityName,
    })?
  >
  _savedClaimAdministrator(String username) async {
    final code = await _storage.getClaimAdminCode();
    if (code == null || code.isEmpty) return null;
    // Builds before `claim_admin_user` existed: the previous login user.
    final owner =
        await _storage.getClaimAdminUser() ?? await _storage.getUsername();
    if (owner == null || owner.toLowerCase() != username.toLowerCase()) {
      await _storage.clearClaimAdministrator();
      return null;
    }
    return (
      code: code,
      name: await _storage.getClaimAdminName(),
      healthFacilityCode: await _storage.getHealthFacilityCode(),
      healthFacilityName: await _storage.getHealthFacilityName(),
    );
  }

  /// Logout and clear secure storage
  Future<void> logout({bool preserveForBiometrics = false}) async {
    if (preserveForBiometrics) {
      await _storage.setSessionActive(false);
    } else {
      await _storage.clearAll();
    }
    state = const AsyncData(null);
  }

  /// The server rejected the token: drop the session but keep the biometric
  /// login choice so the fingerprint button still shows on the login page.
  Future<void> expire() async {
    await _storage.clearSession();
    state = const AsyncData(null);
  }

  Future<bool> hasSavedSession() => _storage.hasSavedCredentials();

  /// Restores the securely stored session only after biometric verification.
  Future<UserSession?> restoreSavedSession() async {
    if (!await _storage.hasSavedCredentials()) return null;
    final username = await _storage.getUsername();
    final token = await _storage.getAuthToken();
    if (username == null || token == null || token.isEmpty) return null;
    final session = UserSession(
      username: username,
      email: await _storage.getEmail(),
      isGuest: false,
      loginMethod: 'biometric',
      token: token,
      claimAdminCode: await _storage.getClaimAdminCode(),
      claimAdminName: await _storage.getClaimAdminName(),
      healthFacilityCode: await _storage.getHealthFacilityCode(),
      healthFacilityName: await _storage.getHealthFacilityName(),
      enrolmentOfficerCode: await _storage.getEnrolmentOfficerCode(),
    );
    await _storage.setSessionActive(true);
    state = AsyncData(session);
    return session;
  }

  /// Update user profile
  Future<void> updateProfile({String? username, String? email}) async {
    final currentState = state.value;
    if (currentState != null) {
      final updatedSession = currentState.copyWith(
        username: username,
        email: email,
      );

      // Update secure storage
      if (!updatedSession.isGuest) {
        await _storage.saveUserCredentials(
          username: username ?? currentState.username ?? '',
          email: email ?? currentState.email,
        );
      }

      state = AsyncData(updatedSession);
    }
  }

  /// Save new auth token (for token refresh)
  Future<void> saveToken(String token) async {
    await _storage.saveAuthToken(token);
    final currentState = state.value;
    if (currentState != null) {
      state = AsyncData(currentState.copyWith(token: token));
    }
  }

  /// Check if session is valid
  bool get isAuthenticated => state.value?.isAuthenticated ?? false;
}
