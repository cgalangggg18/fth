import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:farmm/theme/app_theme.dart';
import '../localization/app_phrases.dart';

/// True when [fields] together mention every word of [query] (case is
/// ignored). An empty query matches everything.
bool matchesAllWords(String query, Iterable<String?> fields) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return true;
  final text = fields.whereType<String>().join(' ').toLowerCase();
  return words.every(text.contains);
}

/// True when [date] is inside [range] (whole days), or there is no range.
/// An order with no date is hidden while a range is set.
bool inDateRange(DateTime? date, DateTimeRange? range) {
  if (range == null) return true;
  if (date == null) return false;
  final local = date.toLocal();
  final day = DateTime(local.year, local.month, local.day);
  final start = DateTime(range.start.year, range.start.month, range.start.day);
  final end = DateTime(range.end.year, range.end.month, range.end.day);
  return !day.isBefore(start) && !day.isAfter(end);
}

/// The search box above an order list, with a calendar button to show
/// only orders from some days. Used by the farmer, buyer and logistics
/// order lists, each in its own colour.
class OrderSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final Color accent;
  final ValueChanged<String> onChanged;
  final DateTimeRange? dates;
  final ValueChanged<DateTimeRange?> onDatesChanged;

  /// What the dates mean, e.g. 'Placed' or 'Delivery date'.
  final String dateLabel;

  const OrderSearchBar({
    super.key,
    required this.controller,
    required this.hint,
    required this.accent,
    required this.onChanged,
    required this.dates,
    required this.onDatesChanged,
    this.dateLabel = 'Placed',
  });

  Future<void> _pickDates(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialDateRange: dates,
      helpText: context.tr('Show orders from these days'),
      saveText: context.tr('Show'),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(colorScheme: Theme.of(context).colorScheme.copyWith(primary: accent)),
        child: child!,
      ),
    );
    if (picked != null) onDatesChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: Colors.grey.shade300),
    );
    final range = dates;
    final format = DateFormat('MMM d');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (context, value, _) => TextField(
                  controller: controller,
                  onChanged: (v) => onChanged(v.trim()),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: context.tr(hint),
                    prefixIcon: Icon(Icons.search, color: accent),
                    suffixIcon: value.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: context.tr('Clear search'),
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              controller.clear();
                              onChanged('');
                            },
                          ),
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.surface,
                    border: border,
                    enabledBorder: border,
                    focusedBorder: border.copyWith(borderSide: BorderSide(color: accent, width: 1.5)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            // At least 48 px, so it is easy to hit with a thumb.
            SizedBox(
              width: 48,
              height: 48,
              child: IconButton.outlined(
                tooltip: context.tr('Filter by date'),
                onPressed: () => _pickDates(context),
                style: IconButton.styleFrom(
                  backgroundColor: range == null ? AppColors.surface : accent.withValues(alpha: 0.12),
                  side: BorderSide(color: range == null ? Colors.grey.shade300 : accent),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: Icon(Icons.calendar_month_outlined, color: accent),
              ),
            ),
          ],
        ),
        if (range != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: InputChip(
              label: TrText(
                '{label}: {from} to {to}',
                values: {
                  'label': context.tr(dateLabel),
                  'from': format.format(range.start),
                  'to': format.format(range.end),
                },
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: accent),
              ),
              backgroundColor: accent.withValues(alpha: 0.10),
              side: BorderSide(color: accent.withValues(alpha: 0.5)),
              deleteIcon: Icon(Icons.close, size: 18, color: accent),
              deleteButtonTooltipMessage: context.tr('Show all dates'),
              onDeleted: () => onDatesChanged(null),
              onPressed: () => _pickDates(context),
            ),
          ),
      ],
    );
  }
}
