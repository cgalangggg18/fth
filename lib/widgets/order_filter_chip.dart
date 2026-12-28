import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// One filter above an order list, e.g. "Waiting (2)". The same shape and
/// size for every role: dark when chosen, white when not.
class OrderFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onSelected;

  /// The role's colour.
  final Color color;

  /// The role's pale colour.
  final Color light;

  /// A small dot in this colour: these orders need the user.
  final Color? dot;

  const OrderFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    required this.color,
    required this.light,
    this.dot,
  });

  @override
  Widget build(BuildContext context) => ChoiceChip(
        avatar: dot == null ? null : Icon(Icons.circle, size: 10, color: dot),
        label: Text(label, maxLines: 1),
        selected: selected,
        onSelected: (_) => onSelected(),
        selectedColor: AppColors.text,
        backgroundColor: AppColors.surface,
        showCheckmark: false,
        side: BorderSide.none,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        labelStyle: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: selected ? Colors.white : AppColors.text,
        ),
      );
}
