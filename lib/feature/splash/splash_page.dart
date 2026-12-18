import 'dart:math' as math;

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/config/onboarding_config.dart';
import 'package:openimis_claim_policy_app/core/config/startup_config.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/data/local/onboarding_preferences.dart';
import 'package:openimis_claim_policy_app/feature/shared/app_flavour/app_config.dart';
import 'package:openimis_claim_policy_app/feature/shared/navigation/app_router.gr.dart';
import 'package:openimis_claim_policy_app/feature/shared/providers/user_session_provider.dart';
import 'package:openimis_claim_policy_app/feature/shared/utils/styles/app_color.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/startup_image.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Start screen: the brand-blue background continues the Android launch
/// screen, then the logo, name, the three workflows and a progress line
/// animate in while the saved session is restored.
@RoutePage()
class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({super.key});

  @override
  ConsumerState<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends ConsumerState<SplashPage>
    with TickerProviderStateMixin {
  /// Shortest time on screen, so the entrance animation is seen.
  static const _minimumDuration = Duration(milliseconds: 2200);

  /// One-off entrance: logo, name, chips and footer, staggered.
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  /// Endless background motion and the pulse around the logo.
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  bool _showAnimatedSplash = false;
  String _status = 'Preparing your workspace…';
  String? _version;

  @override
  void initState() {
    super.initState();
    _loadVersion();
    _restoreSession();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) setState(() => _version = info.version);
    } catch (_) {
      // No version shown (tests, unsupported platform).
    }
  }

  Future<void> _restoreSession() async {
    final onboardingEnabled = ref.read(appConfigProvider).onboardingEnabled;
    if (onboardingEnabled &&
        onboardingSlides.isNotEmpty &&
        !await OnboardingPreferences.isCompleted()) {
      if (mounted) context.router.replace(const OnboardingRoute());
      return;
    }
    if (!mounted) return;

    setState(() => _showAnimatedSplash = true);
    _entrance.forward();
    _loop.repeat();

    final minimum = Future<void>.delayed(_minimumDuration);
    final session = await ref.read(userSessionProvider.future);
    if (!mounted) return;
    setState(() => _status = 'Restoring your session…');
    await minimum;
    if (!mounted) return;

    if (session?.isAuthenticated == true) {
      context.router.replaceAll([const HomeWithTabsRoute()]);
    } else {
      context.router.replace(LoginRoute(title: 'Login'));
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    _loop.dispose();
    super.dispose();
  }

  /// [begin]..[end] slice of the entrance, eased.
  Animation<double> _step(double begin, double end, [Curve? curve]) =>
      CurvedAnimation(
        parent: _entrance,
        curve: Interval(begin, end, curve: curve ?? Curves.easeOutCubic),
      );

  @override
  Widget build(BuildContext context) {
    if (!_showAnimatedSplash) {
      // Same colour as the Android launch screen while onboarding is checked.
      return const Scaffold(backgroundColor: CustomColors.BrandPurple);
    }

    final startup =
        ref.watch(startupConfigProvider).value ?? StartupConfig.defaults;
    final l10n = AppLocalizations.of(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: CustomColors.BrandPurple,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _AnimatedBackdrop(animation: _loop, still: reduceMotion),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  const Spacer(flex: 3),
                  // Logo: pops in, then a ring pulses around it.
                  _Rise(
                    animation: _step(0, 0.45, Curves.easeOutBack),
                    offset: 0,
                    scaleFrom: 0.6,
                    child: _PulsingLogo(
                      pulse: _loop,
                      still: reduceMotion,
                      child: startup.splash.enabled
                          ? StartupImage(
                              config: startup.splash,
                              fallback: const Icon(
                                Icons.health_and_safety_rounded,
                                color: CustomColors.BrandPurple,
                                size: 56,
                              ),
                            )
                          : const Icon(
                              Icons.health_and_safety_rounded,
                              color: CustomColors.BrandPurple,
                              size: 56,
                            ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  _Rise(
                    animation: _step(0.25, 0.6),
                    child: Text(
                      'openIMIS',
                      style: textTheme.headlineMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  _Rise(
                    animation: _step(0.35, 0.7),
                    child: Text(
                      l10n.welcomeSubtitle,
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  // The three workflows of the unified app.
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (index, (icon, label)) in const [
                        (Icons.receipt_long_rounded, 'Claims'),
                        (Icons.family_restroom_rounded, 'Policies'),
                        (Icons.qr_code_scanner_rounded, 'Enquiry'),
                      ].indexed)
                        _Rise(
                          animation: _step(
                            0.5 + index * 0.1,
                            0.8 + index * 0.07,
                          ),
                          child: _FeatureChip(
                            icon: icon,
                            label: context.tr(label),
                          ),
                        ),
                    ],
                  ),
                  const Spacer(flex: 4),
                  // Progress and what is happening.
                  _Rise(
                    animation: _step(0.6, 1),
                    child: Column(
                      children: [
                        SizedBox(
                          width: 180,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              minHeight: 4,
                              color: Colors.white,
                              backgroundColor: Colors.white.withValues(
                                alpha: 0.25,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 300),
                          child: Text(
                            context.tr(_status),
                            key: ValueKey(_status),
                            style: textTheme.bodySmall?.copyWith(
                              color: Colors.white.withValues(alpha: 0.9),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          [
                            context.tr('Powered by openIMIS'),
                            if (_version != null)
                              '${context.tr('Version')} $_version',
                          ].join('  •  '),
                          style: textTheme.labelSmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fades a child in while moving it up by [offset] and growing it from
/// [scaleFrom].
class _Rise extends StatelessWidget {
  const _Rise({
    required this.animation,
    required this.child,
    this.offset = 16,
    this.scaleFrom = 1,
  });

  final Animation<double> animation;
  final Widget child;
  final double offset;
  final double scaleFrom;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final t = animation.value;
      return Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, (1 - t) * offset),
          child: Transform.scale(
            scale: scaleFrom + (1 - scaleFrom) * t,
            child: child,
          ),
        ),
      );
    },
  );
}

/// White logo disc with two rings expanding and fading behind it.
class _PulsingLogo extends StatelessWidget {
  const _PulsingLogo({
    required this.pulse,
    required this.still,
    required this.child,
  });

  final Animation<double> pulse;
  final bool still;
  final Widget child;

  static const double _size = 112;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: _size * 1.9,
    child: AnimatedBuilder(
      animation: pulse,
      builder: (context, logo) => Stack(
        alignment: Alignment.center,
        children: [
          if (!still)
            for (final shift in const [0.0, 0.5])
              _ring(((pulse.value * 3) + shift) % 1.0),
          logo!,
        ],
      ),
      child: Container(
        width: _size,
        height: _size,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: child,
      ),
    ),
  );

  Widget _ring(double t) => Opacity(
    opacity: (1 - t) * 0.45,
    child: Container(
      width: _size + t * _size * 0.85,
      height: _size + t * _size * 0.85,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
    ),
  );
}

class _FeatureChip extends StatelessWidget {
  const _FeatureChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: Colors.white),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

/// Brand-blue gradient with soft circles drifting slowly.
class _AnimatedBackdrop extends StatelessWidget {
  const _AnimatedBackdrop({required this.animation, required this.still});

  final Animation<double> animation;
  final bool still;

  static const _top = Color(0xFF1DA1F2);
  static const _bottom = Color(0xFF0B6FB8);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    builder: (context, _) {
      final angle = still ? 0.0 : animation.value * 2 * math.pi;
      return Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [_top, _bottom],
              ),
            ),
          ),
          _blob(Alignment(-0.9 + 0.15 * math.sin(angle), -0.75), 260, 0.10),
          _blob(Alignment(1.1, -0.1 + 0.12 * math.cos(angle)), 200, 0.08),
          _blob(Alignment(-0.6 + 0.12 * math.cos(angle), 0.95), 300, 0.07),
          _blob(
            Alignment(0.7, 0.55 + 0.1 * math.sin(angle + 1)),
            120,
            0.10,
            color: CustomColors.BrandGreen,
          ),
        ],
      );
    },
  );

  Widget _blob(
    Alignment alignment,
    double size,
    double opacity, {
    Color color = Colors.white,
  }) => Align(
    alignment: alignment,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: opacity),
      ),
    ),
  );
}
