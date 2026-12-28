import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../localization/app_phrases.dart';
import '../models/order_action.dart';

/// Why an order's button can't be used right now, in the server's words.
/// Nothing when it can.
class OrderActionNote extends StatelessWidget {
  final OrderAction? action;

  const OrderActionNote(this.action, {super.key});

  @override
  Widget build(BuildContext context) {
    final a = action;
    if (a == null || a.available || a.reasonText == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 16, color: AppColors.textMuted),
          const SizedBox(width: 6),
          Expanded(child: TrText(a.reasonText!, style: TextStyle(fontSize: 12.5, color: AppColors.textMuted))),
        ],
      ),
    );
  }
}
