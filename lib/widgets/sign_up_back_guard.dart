import 'package:flutter/material.dart';

/// The same Back rules for every sign-up and verification screen. They apply
/// to the Android back button and to every button inside that calls
/// `Navigator.maybePop(context)` (the app bar arrow, "Cancel", ...):
///
/// * while [busy] (a request is being sent) Back does nothing, so the
///   answer is never lost;
/// * [onBack] can handle Back itself, for example to show the previous step
///   of the same screen. It returns true when it did;
/// * when [hasUnsavedInput] returns true, Back asks first, so typed details
///   are not thrown away by one tap.
///
/// Otherwise Back simply closes the screen.
class SignUpBackGuard extends StatelessWidget {
  const SignUpBackGuard({
    super.key,
    required this.child,
    this.busy = false,
    this.onBack,
    this.hasUnsavedInput,
    this.title = goBackTitle,
    this.message = goBackMessage,
    this.leaveLabel = 'Go back',
    this.color,
  });

  /// Texts for a step in the middle of a sign-up.
  static const String goBackTitle = 'Go back?';
  static const String goBackMessage = 'What you typed on this page will be lost.';

  /// Texts for the first step, where Back leaves the sign-up.
  static const String leaveSignUpTitle = 'Leave sign-up?';
  static const String leaveSignUpMessage = 'What you typed will be lost.';

  final Widget child;
  final bool busy;
  final bool Function()? onBack;

  /// Checked when Back is pressed (a function, so screens that don't
  /// rebuild on every key press still give the latest answer).
  final bool Function()? hasUnsavedInput;
  final String title;
  final String message;
  final String leaveLabel;

  /// Colour of the dialog buttons (the screen's theme colour).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    // Back is let through right away only when there is nothing to check.
    final mustCheck = busy || onBack != null || hasUnsavedInput != null;
    return PopScope<Object?>(
      canPop: !mustCheck,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || busy) return;
        if (onBack?.call() ?? false) return;
        if (hasUnsavedInput?.call() ?? false) {
          final leave = await confirmLeave(
            context,
            title: title,
            message: message,
            leaveLabel: leaveLabel,
            color: color,
          );
          if (!leave || !context.mounted) return;
        }
        // Never pop the very first screen (that would leave a blank app).
        final navigator = Navigator.of(context);
        if (navigator.canPop()) navigator.pop(result);
      },
      child: child,
    );
  }
}

/// Asks before leaving a form. True when the user chose to leave.
Future<bool> confirmLeave(
  BuildContext context, {
  String title = SignUpBackGuard.goBackTitle,
  String message = SignUpBackGuard.goBackMessage,
  String leaveLabel = 'Go back',
  Color? color,
}) async {
  final buttonStyle = TextButton.styleFrom(foregroundColor: color);
  final leave = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          style: buttonStyle,
          child: const Text('Stay'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          style: buttonStyle,
          child: Text(leaveLabel),
        ),
      ],
    ),
  );
  return leave ?? false;
}
