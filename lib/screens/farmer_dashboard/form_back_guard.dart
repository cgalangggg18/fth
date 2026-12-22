import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../localization/app_phrases.dart';
import '../../widgets/pull_down_to_close.dart';

// One Back rule for every farmer form (bottom sheets and dialogs):
// - while a save is running, Back does nothing, so the save can finish and
//   its result is never lost;
// - when the farmer typed or picked something that isn't saved, Back first
//   asks "Discard your changes?";
// - otherwise Back closes the form right away.
// Pulling a sheet down, tapping outside a sheet or dialog and close (X)
// buttons that call
// Navigator.maybePop follow the same rule. Save and Cancel buttons that pop
// the form themselves are not affected.

/// Asks whether to throw away unsaved input. True means "Discard".
Future<bool> confirmDiscardChanges(BuildContext context) async {
  final discard = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const TrText('Discard your changes?'),
      content: const TrText('What you entered here is not saved yet.'),
      actions: [
        TextButton(
          // The farmer green: the app theme's primary colour is Material purple.
          style: TextButton.styleFrom(foregroundColor: const Color(0xFF2E7D32)),
          onPressed: () => Navigator.pop(ctx, false),
          child: const TrText('Keep editing'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: AppColors.ink(Colors.red.shade700)),
          onPressed: () => Navigator.pop(ctx, true),
          child: const TrText('Discard'),
        ),
      ],
    ),
  );
  return discard == true;
}

/// Wraps a form so Back follows the rule above.
class FormBackGuard extends StatefulWidget {
  const FormBackGuard({
    super.key,
    this.saving = false,
    required this.hasChanges,
    this.isSheet = false,
    required this.child,
  });

  /// A save request is running: Back waits until it ends.
  final bool saving;

  /// Checked when Back is pressed: true when something isn't saved yet.
  /// (A function, so forms that don't rebuild on every key press still work.)
  final bool Function() hasChanges;

  /// True for a bottom sheet: pulling it down closes it by the same rule.
  final bool isSheet;

  final Widget child;

  @override
  State<FormBackGuard> createState() => _FormBackGuardState();
}

class _FormBackGuardState extends State<FormBackGuard> {
  /// True while "Discard your changes?" is open, so it can't open twice.
  bool _asking = false;

  Future<void> _onBack(bool didPop, Object? result) async {
    if (didPop || widget.saving || _asking) return;
    if (widget.hasChanges()) {
      _asking = true;
      final discard = await confirmDiscardChanges(context);
      _asking = false;
      if (!discard) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // Never closes by itself: _onBack decides, so the check always uses the
    // latest input.
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: _onBack,
      child: widget.isSheet ? PullDownToClose(child: widget.child) : widget.child,
    );
  }
}
