import 'dart:math' show max;

import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../localization/app_phrases.dart';
import '../screens/farmer_dashboard/crop_sheet_common.dart' show kSheetGreen, kSheetGreenDark;
import '../utils/crop_growth.dart' show dayOf;
import '../utils/crop_today.dart';

/// Names and colours of the jobs on the calendars.
extension CropWorkLook on CropWork {
  String get label => switch (this) {
        CropWork.landPreparation => 'Land preparation',
        CropWork.planting => 'Planting',
        CropWork.harvest => 'Harvest',
      };

  /// The first and last day, and the bar on the job's card.
  Color get color => switch (this) {
        CropWork.landPreparation => const Color(0xFF6D4C41),
        CropWork.planting => const Color(0xFF1565C0),
        CropWork.harvest => const Color(0xFF2E7D32),
      };

  /// The days in between.
  Color get band => switch (this) {
        CropWork.landPreparation => const Color(0xFFD7CCC8),
        CropWork.planting => const Color(0xFFBBDEFB),
        CropWork.harvest => const Color(0xFFC8E6C9),
      };
}

bool spanCovers(CropWorkSpan span, DateTime day) => !day.isBefore(span.start) && !day.isAfter(span.end);

/// One month with each job's days filled from its first day until its last.
/// Used for all crops together and for one crop's own calendar.
class CropMonthCalendar extends StatelessWidget {
  static final DateFormat _monthName = DateFormat('MMMM yyyy');
  static final DateFormat _dayName = DateFormat('EEEE, MMM d');
  static const List<String> _weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  /// The first day of the month shown.
  final DateTime month;
  final List<CropWorkSpan> spans;
  final DateTime? selected;
  final ValueChanged<DateTime> onMonth;

  /// Null when the days can't be tapped.
  final ValueChanged<DateTime>? onDay;

  /// What the colours mean, under the month.
  final bool showLegend;

  /// The first day that can be picked; earlier days are faded.
  final DateTime? firstDay;

  const CropMonthCalendar({
    super.key,
    required this.month,
    required this.spans,
    required this.onMonth,
    this.selected,
    this.onDay,
    this.showLegend = true,
    this.firstDay,
  });

  @override
  Widget build(BuildContext context) {
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final blanks = month.weekday % 7; // The week starts on Sunday.
    final weeks = ((blanks + daysInMonth) / 7).ceil();
    // Room for the number with large text too.
    final height = max(46.0, MediaQuery.textScalerOf(context).scale(15) + 26);
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: context.tr('Previous month'),
              onPressed: () => onMonth(DateTime(month.year, month.month - 1)),
              icon: const Icon(Icons.chevron_left, color: kSheetGreenDark),
            ),
            Expanded(
              child: Text(
                _monthName.format(month),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: kSheetGreenDark),
              ),
            ),
            IconButton(
              tooltip: context.tr('Next month'),
              onPressed: () => onMonth(DateTime(month.year, month.month + 1)),
              icon: const Icon(Icons.chevron_right, color: kSheetGreenDark),
            ),
          ],
        ),
        Row(
          children: [
            for (final d in _weekdays)
              Expanded(
                child: Text(
                  d,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.textMuted),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var week = 0; week < weeks; week++)
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(child: _dayCell(context, week * 7 + i - blanks + 1, daysInMonth, height)),
            ],
          ),
        if (showLegend) ...[
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 6,
            children: [for (final w in CropWork.values) _legend(w)],
          ),
        ],
      ],
    );
  }

  Widget _legend(CropWork w) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: w.band,
              shape: BoxShape.circle,
              border: Border.all(color: w.color, width: 3),
            ),
          ),
          const SizedBox(width: 5),
          TrText(w.label, style: TextStyle(fontSize: 12, color: AppColors.text)),
        ],
      );

  /// A day, filled when there is work: a dark circle on a job's first and
  /// last day, a light band in between. When jobs overlap, the band is the
  /// harvest's (then planting's) and a line under the number marks the other.
  Widget _dayCell(BuildContext context, int number, int daysInMonth, double height) {
    if (number < 1 || number > daysInMonth) return SizedBox(height: height);
    final day = DateTime(month.year, month.month, number);
    final before = DateTime(day.year, day.month, day.day - 1);
    final after = DateTime(day.year, day.month, day.day + 1);
    final here = spans.where((j) => spanCovers(j, day)).toList();
    final kinds = {for (final j in here) j.work};
    final main = CropWork.values.reversed.where(kinds.contains).firstOrNull;
    final mine = here.where((j) => j.work == main).toList();
    final edge = mine.any((j) => j.start == day || j.end == day);
    final joinsLeft = mine.any((j) => spanCovers(j, before));
    final joinsRight = mine.any((j) => spanCovers(j, after));
    final selected = day == this.selected;
    final isToday = day == dayOf(DateTime.now());
    final faded = main == null && firstDay != null && day.isBefore(firstDay!);
    final others = CropWork.values.where((k) => k != main && kinds.contains(k)).toList();

    return Semantics(
      button: onDay != null,
      selected: selected,
      label: [_dayName.format(day), for (final k in CropWork.values) if (kinds.contains(k)) context.tr(k.label)].join(', '),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(height / 2),
        onTap: onDay == null ? null : () => onDay!(day),
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (main != null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: ColoredBox(color: joinsLeft ? main.band : Colors.transparent)),
                    Expanded(child: ColoredBox(color: joinsRight ? main.band : Colors.transparent)),
                  ],
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: edge ? main?.color : null,
                  borderRadius: BorderRadius.circular(height / 2),
                  border: selected
                      ? Border.all(color: edge ? Colors.black87 : kSheetGreenDark, width: 2.5)
                      : (isToday ? Border.all(color: edge ? Colors.white : kSheetGreen, width: 1.5) : null),
                ),
              ),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '$number',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.2,
                      fontWeight: main != null || isToday || selected ? FontWeight.bold : FontWeight.w500,
                      color: edge
                          ? Colors.white
                          : (faded ? Colors.black26 : (isToday ? kSheetGreenDark : AppColors.text)),
                    ),
                  ),
                  if (others.isNotEmpty)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (final k in others)
                          Container(
                            width: 12,
                            height: 4,
                            margin: const EdgeInsets.symmetric(horizontal: 1),
                            decoration: BoxDecoration(
                              color: edge ? k.band : k.color,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "In 19 days", "Now" or "Done" for the days [start] to [end].
class SpanWhen extends StatelessWidget {
  final DateTime start;
  final DateTime end;
  final Color color;

  const SpanWhen({super.key, required this.start, required this.end, required this.color});

  @override
  Widget build(BuildContext context) {
    final today = dayOf(DateTime.now());
    final style = TextStyle(fontSize: 12.5, color: AppColors.textMuted);
    if (today.isAfter(end)) return TrText('Done', style: style);
    if (!today.isBefore(start)) {
      return TrText('Now', style: style.copyWith(fontWeight: FontWeight.bold, color: color));
    }
    final days = daysInSpan(today, start) - 1;
    return days == 1 ? TrText('Tomorrow', style: style) : TrText('In {n} days', values: {'n': days}, style: style);
  }
}

/// "Jan 15 until Feb 14 · 31 days".
class SpanDates extends StatelessWidget {
  static final DateFormat _date = DateFormat('MMM d');

  final DateTime start;
  final DateTime end;

  const SpanDates({super.key, required this.start, required this.end});

  @override
  Widget build(BuildContext context) {
    final days = daysInSpan(start, end);
    final date = TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.text);
    final small = TextStyle(fontSize: 12.5, color: AppColors.textMuted);
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(_date.format(start), style: date),
        if (days > 1) ...[
          TrText('until', style: small),
          Text(_date.format(end), style: date),
          TrText('{n} days', values: {'n': days}, style: small),
        ] else
          TrText('1 day', style: small),
      ],
    );
  }
}
