import 'package:flutter/material.dart';

import '../localization/app_phrases.dart';
import '../theme/app_theme.dart';

/// The order number, highlighted in the role's colour so it is the first
/// thing seen on an order. The same size as the [OrderStatusTag] across from
/// it: only the solid colour makes it stand out.
class OrderNumberBadge extends StatelessWidget {
  /// "Order #7".
  final String label;
  final Color color;

  const OrderNumberBadge({super.key, required this.label, required this.color});

  @override
  Widget build(BuildContext context) =>
      _OrderPill(label: label, color: RoleTone.forAccent(color).onButton, background: color, weight: FontWeight.w900);
}

/// The status of an order, delivery or trip ("Completed"), pale so the order
/// number stays the highlight.
class OrderStatusTag extends StatelessWidget {
  final String label;
  final Color color;
  final Color background;

  const OrderStatusTag({super.key, required this.label, required this.color, required this.background});

  @override
  Widget build(BuildContext context) =>
      _OrderPill(label: label, color: color, background: background, weight: FontWeight.w600);
}

class _OrderPill extends StatelessWidget {
  final String label;
  final Color color;
  final Color background;
  final FontWeight weight;

  const _OrderPill({required this.label, required this.color, required this.background, required this.weight});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(20)),
        child: TrText(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, height: 1.3, fontWeight: weight, color: color),
        ),
      );
}
