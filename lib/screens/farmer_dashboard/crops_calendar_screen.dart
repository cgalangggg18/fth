import 'dart:math' show max;

import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../localization/app_phrases.dart';
import '../../models/crop_opex.dart';
import '../../providers/crop_opex_controller.dart';
import '../../utils/crop_today.dart';
import '../../widgets/app_header.dart';
import '../../widgets/crop_month_calendar.dart';
import 'crop_info.dart' show OpenCropSheet;
import 'crop_sheet_common.dart';
import 'farmer_crop_detail_sheet.dart' show CropSection;

/// One job of one crop, with its first and last day.
typedef _Job = ({OpexCrop crop, CropWorkSpan span});

bool _covers(_Job job, DateTime day) => spanCovers(job.span, day);

/// Every crop's land preparation, planting and harvest on one month view:
/// a job's days are filled from its first day until its last. Below are the
/// month's jobs with their dates; tap a day for that day only, or a job to
/// open the crop's calendar.
class CropsCalendarScreen extends StatefulWidget {
  final CropOpexController controller;
  final OpenCropSheet onOpenListing;

  const CropsCalendarScreen({super.key, required this.controller, required this.onOpenListing});

  @override
  State<CropsCalendarScreen> createState() => _CropsCalendarScreenState();
}

class _CropsCalendarScreenState extends State<CropsCalendarScreen> {
  static final DateFormat _dayName = DateFormat('EEEE, MMM d');

  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  /// The day tapped; null shows the whole month's work.
  DateTime? _selected;

  /// Every job of every crop, the earliest first.
  List<_Job> _allJobs() => [
        for (final crop in widget.controller.crops)
          if (crop.calendar != null)
            for (final span in cropWorkSpans(crop.calendar!)) (crop: crop, span: span),
      ]..sort((a, b) => a.span.start.compareTo(b.span.start));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: pageAppBar(title: 'All crops calendar'),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final selected = _selected;
          final lastDay = DateTime(_month.year, _month.month + 1, 0);
          final monthJobs = [
            for (final j in _allJobs())
              if (!j.span.end.isBefore(_month) && !j.span.start.isAfter(lastDay)) j,
          ];
          final shown = selected == null ? monthJobs : monthJobs.where((j) => _covers(j, selected)).toList();
          int harvestsOn(DateTime day) =>
              shown.where((j) => j.span.work == CropWork.harvest && _covers(j, day)).length;
          // The most crops harvested on one of the days shown.
          final harvests = selected != null
              ? harvestsOn(selected)
              : [
                  for (var d = 1; d <= lastDay.day; d++) harvestsOn(DateTime(_month.year, _month.month, d)),
                ].reduce(max);
          return RefreshIndicator(
            color: kSheetGreen,
            onRefresh: widget.controller.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                if (!widget.controller.hasLoaded) const LinearProgressIndicator(color: kSheetGreen, minHeight: 2),
                SheetCard(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                  child: CropMonthCalendar(
                    month: _month,
                    spans: [for (final j in monthJobs) j.span],
                    selected: selected,
                    onMonth: (month) => setState(() {
                      _month = month;
                      _selected = null;
                    }),
                    onDay: (day) => setState(() => _selected = day == selected ? null : day),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TrText(
                        selected == null ? 'Work this month' : _dayName.format(selected),
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
                      ),
                    ),
                    if (selected != null)
                      TextButton(
                        onPressed: () => setState(() => _selected = null),
                        style: TextButton.styleFrom(foregroundColor: kSheetGreenDark),
                        child: const TrText('Show whole month'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (harvests > 1) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline, size: 16, color: Color(0xFFE65100)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TrText(
                          '{n} crops to harvest at the same time. Plan your workers and transport.',
                          values: {'n': harvests},
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFFE65100)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                if (shown.isEmpty)
                  SheetCard(
                    child: TrText(
                      selected == null ? 'No farm work planned this month.' : 'No farm work planned on this day.',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                for (final j in shown) _jobCard(j),
              ],
            ),
          );
        },
      ),
    );
  }

  /// A job's crop, and from what day until what day it runs.
  Widget _jobCard(_Job job) {
    final listing = job.crop.listing;
    final span = job.span;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SheetCard(
        padding: EdgeInsets.zero,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.cardRadius),
            onTap: listing == null ? null : () => widget.onOpenListing(listing, CropSection.calendar),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 10,
                      decoration: BoxDecoration(color: span.work.color, borderRadius: BorderRadius.circular(5)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${job.crop.emoji} ${context.cropName(job.crop.name)}: ${context.tr(span.work.label)}',
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.text),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SpanWhen(start: span.start, end: span.end, color: span.work.color),
                            ],
                          ),
                          const SizedBox(height: 6),
                          SpanDates(start: span.start, end: span.end),
                        ],
                      ),
                    ),
                    if (listing != null) const Icon(Icons.chevron_right, color: Colors.black38),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
