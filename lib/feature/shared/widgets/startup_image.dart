import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:openimis_claim_policy_app/core/config/startup_config.dart';

class StartupImage extends StatelessWidget {
  const StartupImage({
    required this.config,
    super.key,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.fallback,
  });

  final StartupImageConfig config;
  final BoxFit fit;
  final Alignment alignment;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    if (!config.enabled) return const SizedBox.shrink();
    if (config.asset.toLowerCase().endsWith('.json')) {
      return Lottie.asset(
        config.asset,
        fit: fit,
        alignment: alignment,
        errorBuilder: (_, _, _) => fallback ?? const SizedBox.shrink(),
      );
    }
    return Image.asset(
      config.asset,
      fit: fit,
      alignment: alignment,
      errorBuilder: (_, _, _) => fallback ?? const SizedBox.shrink(),
    );
  }
}
