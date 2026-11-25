import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class StartupImageConfig {
  const StartupImageConfig({required this.enabled, required this.asset});

  final bool enabled;
  final String asset;

  factory StartupImageConfig.fromJson(
    Object? source, {
    required StartupImageConfig fallback,
  }) {
    if (source is! Map<String, dynamic>) return fallback;
    return StartupImageConfig(
      enabled: source['enabled'] as bool? ?? fallback.enabled,
      asset: source['asset']?.toString().trim().isNotEmpty == true
          ? source['asset'].toString().trim()
          : fallback.asset,
    );
  }
}

class StartupConfig {
  const StartupConfig({
    required this.loginBackground,
    required this.loginLogo,
    required this.onboarding,
    required this.settings,
    required this.splash,
  });

  static const defaults = StartupConfig(
    loginBackground: StartupImageConfig(
      enabled: false,
      asset: 'assets/images/login-background.jpg',
    ),
    loginLogo: StartupImageConfig(
      enabled: true,
      asset: 'assets/images/openimis-logo.png',
    ),
    onboarding: StartupImageConfig(
      enabled: true,
      asset: 'assets/lottie/openimis-logo.json',
    ),
    settings: StartupImageConfig(
      enabled: false,
      asset: 'assets/images/openimis-logo.png',
    ),
    splash: StartupImageConfig(
      enabled: true,
      asset: 'assets/images/openimis-logo.png',
    ),
  );

  final StartupImageConfig loginBackground;
  final StartupImageConfig loginLogo;
  final StartupImageConfig onboarding;
  final StartupImageConfig settings;
  final StartupImageConfig splash;

  factory StartupConfig.fromJson(Map<String, dynamic> json) => StartupConfig(
    loginBackground: StartupImageConfig.fromJson(
      json['loginBackground'],
      fallback: defaults.loginBackground,
    ),
    loginLogo: StartupImageConfig.fromJson(
      json['loginLogo'],
      fallback: defaults.loginLogo,
    ),
    onboarding: StartupImageConfig.fromJson(
      json['onboarding'],
      fallback: defaults.onboarding,
    ),
    settings: StartupImageConfig.fromJson(
      json['settings'],
      fallback: defaults.settings,
    ),
    splash: StartupImageConfig.fromJson(
      json['splash'],
      fallback: defaults.splash,
    ),
  );

  static Future<StartupConfig> load() async {
    try {
      final source = await rootBundle.loadString(
        'assets/config/startup_config.json',
      );
      return StartupConfig.fromJson(jsonDecode(source) as Map<String, dynamic>);
    } catch (_) {
      return defaults;
    }
  }
}

final startupConfigProvider = FutureProvider<StartupConfig>(
  (ref) => StartupConfig.load(),
);
