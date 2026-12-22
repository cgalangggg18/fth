import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// One filter above an order list, e.g. "Waiting (2)". The same shape and
/// size for every role: pale with an outline in the role's colour when
/// chosen, white with a grey outline when not.
class OrderFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onSelected;

  /// The role's colour for the chosen chip's outline and text.
  final Color color;

  /// The role's pale colour behind the chosen chip.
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
        selectedColor: light,
        backgroundColor: AppColors.surface,
        showCheckmark: false,
        side: BorderSide(color: selected ? color : Colors.grey.shade300),
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.bold,
          color: selected ? color : AppColors.textMuted,
        ),
      );
}
