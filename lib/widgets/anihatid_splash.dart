import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The AniHatid startup screen, shown while the app checks the saved login.
///
/// It continues the phone's own launch screen (same Ani green, same logo
/// mark): the mark settles in, the name and tagline rise into place, and
/// three dots pulse until the app is ready. When the free server is slow to
/// wake up, a line after a few seconds says so, so nobody thinks the app is
/// stuck. With "Remove animations" on in the phone's settings, everything
/// appears at once without moving.
class AniHatidSplash extends StatefulWidget {
  const AniHatidSplash({super.key});

  /// Ani green, the same colour as the native launch screens.
  static const Color green = Color(0xFF2E7D32);

  @override
  State<AniHatidSplash> createState() => _AniHatidSplashState();
}

class _AniHatidSplashState extends State<AniHatidSplash> with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final AnimationController _dots = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
  Timer? _slowTimer;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _slowTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _intro.value = 1;
      _dots.stop();
    } else if (!_intro.isAnimating && _intro.value == 0) {
      _intro.forward();
      _dots.repeat();
    }
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    _intro.dispose();
    _dots.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mark = CurvedAnimation(parent: _intro, curve: const Interval(0, 0.6, curve: Curves.easeOutBack));
    final words = CurvedAnimation(parent: _intro, curve: const Interval(0.35, 1, curve: Curves.easeOutCubic));

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: AniHatidSplash.green,
        body: SafeArea(
          child: Column(
            children: [
              const Spacer(flex: 5),
              AnimatedBuilder(
                animation: _intro,
                builder: (context, child) => Opacity(
                  opacity: mark.value.clamp(0.0, 1.0),
                  child: Transform.scale(scale: 0.8 + 0.2 * mark.value, child: child),
                ),
                child: Image.asset(
                  'assets/images/anihatid_mark.png',
                  width: 132,
                  height: 132,
                  semanticLabel: 'AniHatid',
                ),
              ),
              const SizedBox(height: 18),
              AnimatedBuilder(
                animation: _intro,
                builder: (context, child) => Opacity(
                  opacity: words.value,
                  child: Transform.translate(offset: Offset(0, 16 * (1 - words.value)), child: child),
                ),
                child: Column(
                  children: [
                    const Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: 'Ani', style: TextStyle(color: Color(0xFFC5E1A5))),
                          TextSpan(text: 'Hatid', style: TextStyle(color: Color(0xFFFFB74D))),
                        ],
                      ),
                      // Never scaled: the logo keeps its size with large text.
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, letterSpacing: -0.5),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Mula bukid, hatid sa negosyo',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 15, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              const Spacer(flex: 4),
              _PulsingDots(animation: _dots),
              const SizedBox(height: 14),
              AnimatedOpacity(
                opacity: _slow ? 1 : 0,
                duration: const Duration(milliseconds: 400),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Text(
                    'Connecting to AniHatid… the first start can take up to a minute.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(height: 36),
            ],
          ),
        ),
      ),
    );
  }
}

/// Three dots that brighten one after another.
class _PulsingDots extends StatelessWidget {
  final Animation<double> animation;
  const _PulsingDots({required this.animation});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Builder(builder: (context) {
                // Each dot peaks a third of a cycle after the one before.
                final t = (animation.value - i / 3) % 1.0;
                final glow = t < 0.5 ? t * 2 : (1 - t) * 2;
                return Container(
                  width: 9,
                  height: 9,
                  margin: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.35 + 0.65 * glow),
                    shape: BoxShape.circle,
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
