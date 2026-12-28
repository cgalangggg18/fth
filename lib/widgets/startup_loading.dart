import 'dart:async';
import 'package:farmm/theme/app_theme.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../localization/app_phrases.dart';
import 'farm_scenery.dart';

/// Shown while the app checks the saved login: the name
/// over a farm and a spinner. When the
/// free server is slow to wake up, a line after a few seconds says so, so
/// nobody thinks the app is stuck.
class StartupLoading extends StatefulWidget {
  const StartupLoading({super.key});

  @override
  State<StartupLoading> createState() => _StartupLoadingState();
}

class _StartupLoadingState extends State<StartupLoading> {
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
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const tone = RoleTone.farmer;
    return Scaffold(
      backgroundColor: tone.head,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Stack(
          children: [
            const Positioned(left: 0, right: 0, bottom: 0, height: 260, child: FarmScenery()),
            SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Spacer(flex: 3),
                  const Text(
                    'FTH',
                    textAlign: TextAlign.center,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(fontSize: 76, fontWeight: FontWeight.w900, letterSpacing: 2, height: 1, color: Colors.white),
                  ),
                  const SizedBox(height: 14),
                  const TrText(
                    'From the farm to your business',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: Colors.white),
                  ),
                  const SizedBox(height: 36),
                  const Center(
                    child: SizedBox(width: 30, height: 30, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3)),
                  ),
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: AnimatedOpacity(
                      opacity: _slow ? 1 : 0,
                      duration: const Duration(milliseconds: 400),
                      child: const TrText(
                        'Connecting to the server. This can take up to a minute the first time.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, color: Colors.white, height: 1.4),
                      ),
                    ),
                  ),
                  const Spacer(flex: 5),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
