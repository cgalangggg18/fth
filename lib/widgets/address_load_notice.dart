import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';

/// Shown under the address dropdowns of the sign-up forms.
///
/// - While an address list is downloading: a small spinner and a message.
/// - When a download failed (no internet, weak signal): an error message
///   with a "Try again" button.
/// - Otherwise it shows nothing.
class AddressLoadNotice extends StatelessWidget {
  /// True while an address list is being downloaded.
  final bool loading;

  /// What "Try again" runs. Null means there is no error to show.
  final VoidCallback? onRetry;

  /// The screen's own colour (farmer green, logistics blue).
  final Color color;

  const AddressLoadNotice({
    super.key,
    required this.loading,
    required this.onRetry,
    required this.color,
  });

  static const String loadingMessage = 'Loading the address list...';
  static const String errorMessage =
      'Could not load the address list. Check your internet connection and try again.';
  static const String retryLabel = 'Try again';

  @override
  Widget build(BuildContext context) {
    if (onRetry != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              errorMessage,
              style: TextStyle(fontSize: 13, color: Colors.redAccent, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              icon: Icon(Icons.refresh, color: color),
              label: Text(retryLabel, style: TextStyle(color: color)),
            ),
          ],
        ),
      );
    }
    if (loading) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            ),
            const SizedBox(width: 12),
            const Expanded(child: Text(loadingMessage, style: TextStyle(color: AppColors.grey))),
          ],
        ),
      );
    }
    return const SizedBox.shrink();
  }
}
