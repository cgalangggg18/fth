import 'package:flutter/material.dart';

import '../localization/app_phrases.dart';
import '../screens/authentication_screen.dart';
import '../services/phone_check.dart';

/// Under the mobile number of a sign-up: "Is this your number?" with a
/// "Log in" button, only while the typed number already has an account.
/// It scrolls itself into view, because "Continue" is at the bottom.
class PhoneTakenNotice extends StatefulWidget {
  final TextEditingController controller;

  const PhoneTakenNotice({super.key, required this.controller});

  @override
  State<PhoneTakenNotice> createState() => _PhoneTakenNoticeState();
}

class _PhoneTakenNoticeState extends State<PhoneTakenNotice> {
  @override
  void initState() {
    super.initState();
    PhoneCheck.revision.addListener(_showOnScreen);
    _showOnScreen();
  }

  @override
  void dispose() {
    PhoneCheck.revision.removeListener(_showOnScreen);
    super.dispose();
  }

  void _showOnScreen() {
    if (!PhoneCheck.isKnownUsed(widget.controller.text)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(context, alignment: 0.5, duration: const Duration(milliseconds: 300));
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.controller, PhoneCheck.revision]),
        builder: (context, _) {
          if (!PhoneCheck.isKnownUsed(widget.controller.text)) return const SizedBox.shrink();
          return Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                Expanded(
                  child: TrText(
                    'Is this your number? Log in instead.',
                    style: TextStyle(fontSize: 14, height: 1.35, color: Colors.red.shade900),
                  ),
                ),
                TextButton(
                  onPressed: () => AuthenticationScreen.backToLogin(context),
                  style: TextButton.styleFrom(foregroundColor: Colors.red.shade900),
                  child: const TrText('Log in'),
                ),
              ],
            ),
          );
        },
      );
}

/// The "Continue" button's content while the number is being checked.
class CheckingNumber extends StatelessWidget {
  final Color color;

  const CheckingNumber({super.key, required this.color});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: color, strokeWidth: 2)),
          const SizedBox(width: 12),
          Flexible(child: TrText('Checking your number…', style: TextStyle(color: color))),
        ],
      );
}
