import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:intl/intl.dart';
import '../localization/app_phrases.dart';
import '../models/order_history.dart';

/// "Order history": every status change of a v3 Order, oldest first, with
/// who did it and when. Collapsed until tapped.
class OrderTimeline extends StatelessWidget {
  final List<OrderHistoryStep> steps;
  final Color accent;

  const OrderTimeline({super.key, required this.steps, required this.accent});

  static final DateFormat _when = DateFormat('MMM d, h:mm a');

  @override
  Widget build(BuildContext context) {
    if (steps.isEmpty) return const SizedBox.shrink();
    return Theme(
      // No divider lines around the tile.
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 6),
        dense: true,
        iconColor: AppColors.strong,
        collapsedIconColor: AppColors.textFaint,
        leading: Icon(Icons.timeline, color: AppColors.strong, size: 20),
        title: TrText(
          'Order history ({count})',
          values: {'count': steps.length},
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.strong),
        ),
        children: [
          for (int i = 0; i < steps.length; i++) _row(context, steps[i], last: i == steps.length - 1),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, OrderHistoryStep step, {required bool last}) {
    final color = step.isStop ? Colors.red.shade600 : (last ? accent : AppColors.textFaint);
    final by = step.byLabel;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 22,
            child: Column(
              children: [
                const SizedBox(height: 4),
                Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                if (!last) Expanded(child: Container(width: 2, color: AppColors.edge)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [context.tr(step.label), if (by.isNotEmpty) context.tr(by)].join(' '),
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: step.isStop ? Colors.red.shade700 : AppColors.text),
                  ),
                  if (step.at != null)
                    Text(_when.format(step.at!), style: TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                  if (step.note != null)
                    Text(step.note!, style: TextStyle(fontSize: 11.5, color: AppColors.textMuted, fontStyle: FontStyle.italic)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
