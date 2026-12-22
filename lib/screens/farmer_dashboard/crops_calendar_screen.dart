import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../localization/app_phrases.dart';
import '../../models/crop_opex.dart';
import '../../providers/crop_opex_controller.dart';
import '../../utils/crop_growth.dart' show dayOf;
import '../../utils/crop_today.dart';
import '../../widgets/app_header.dart';
import 'crop_info.dart' show OpenCropSheet;
import 'crop_sheet_common.dart';
import 'farmer_crop_detail_sheet.dart' show CropSection;

extension on CropWork {
  String get label => switch (this) {
        CropWork.landPreparation => 'Land preparation',
        CropWork.planting => 'Planting',
        CropWork.harvest => 'Harvest',
      };

  Color get color => switch (this) {
        CropWork.landPreparation => const Color(0xFF8D6E63),
        CropWork.planting => const Color(0xFF1E88E5),
        CropWork.harvest => const Color(0xFF2E7D32),
      };
}

typedef _Work = ({OpexCrop crop, CropWork work});

/// Every crop's land preparation, planting and harvest on one month view.
/// Tap a day to see its crops; tap a crop to open its calendar.
class CropsCalendarScreen extends StatefulWidget {
  final CropOpexController controller;
  final OpenCropSheet onOpenListing;

  const CropsCalendarScreen({super.key, required this.controller, required this.onOpenListing});

  @override
  State<CropsCalendarScreen> createState() => _CropsCalendarScreenState();
}

class _CropsCalendarScreenState extends State<CropsCalendarScreen> {
  static final DateFormat _monthName = DateFormat('MMMM yyyy');
  static final DateFormat _dayName = DateFormat('EEEE, MMM d');
  static const List<String> _weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  late DateTime _selected = dayOf(DateTime.now());
  late DateTime _month = DateTime(_selected.year, _selected.month);

  List<_Work> _workOn(DateTime day) => [
        for (final crop in widget.controller.crops)
          if (crop.calendar != null)
            for (final work in cropWorkOn(crop.calendar!, day)) (crop: crop, work: work),
      ];

  void _showMonth(int offset) => setState(() {
        _month = DateTime(_month.year, _month.month + offset);
        final now = dayOf(DateTime.now());
        // Today when it is in the month shown, else the month's first day.
        _selected = now.year == _month.year && now.month == _month.month ? now : _month;
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: pageAppBar(title: 'All crops calendar'),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final work = _workOn(_selected);
          final harvests = work.where((w) => w.work == CropWork.harvest).length;
          return RefreshIndicator(
            color: kSheetGreen,
            onRefresh: widget.controller.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                SheetCard(padding: const EdgeInsets.fromLTRB(8, 4, 8, 12), child: _monthView(context)),
                const SizedBox(height: 16),
                Text(
                  _dayName.format(_selected),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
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
                if (work.isEmpty)
                  SheetCard(
                    child: TrText('No farm work planned on this day.', style: TextStyle(color: AppColors.textMuted)),
                  ),
                for (final w in work) _cropRow(w),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _monthView(BuildContext context) {
    final first = _month;
    final daysInMonth = DateTime(first.year, first.month + 1, 0).day;
    final blanks = first.weekday % 7; // The week starts on Sunday.
    final weeks = ((blanks + daysInMonth) / 7).ceil();
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: context.tr('Previous month'),
              onPressed: () => _showMonth(-1),
              icon: const Icon(Icons.chevron_left, color: kSheetGreenDark),
            ),
            Expanded(
              child: Text(
                _monthName.format(_month),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: kSheetGreenDark),
              ),
            ),
            IconButton(
              tooltip: context.tr('Next month'),
              onPressed: () => _showMonth(1),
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(child: _dayCell(week * 7 + i - blanks + 1, daysInMonth)),
            ],
          ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 14,
          runSpacing: 6,
          children: [
            for (final w in CropWork.values)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 14,
                    height: 5,
                    decoration: BoxDecoration(color: w.color, borderRadius: BorderRadius.circular(3)),
                  ),
                  const SizedBox(width: 5),
                  TrText(w.label, style: TextStyle(fontSize: 12, color: AppColors.text)),
                ],
              ),
          ],
        ),
      ],
    );
  }

  /// A day's number and a bar for each kind of work; blank outside the month.
  Widget _dayCell(int number, int daysInMonth) {
    if (number < 1 || number > daysInMonth) return const SizedBox(height: 50);
    final day = DateTime(_month.year, _month.month, number);
    final kinds = {for (final w in _workOn(day)) w.work};
    final selected = day == _selected;
    final isToday = day == dayOf(DateTime.now());
    return Semantics(
      button: true,
      selected: selected,
      label: [_dayName.format(day), for (final k in CropWork.values) if (kinds.contains(k)) context.tr(k.label)].join(', '),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _selected = day),
        child: Container(
          constraints: const BoxConstraints(minHeight: 50),
          margin: const EdgeInsets.all(1),
          padding: const EdgeInsets.fromLTRB(4, 5, 4, 4),
          decoration: BoxDecoration(
            color: selected ? AppColors.pale(kSheetGreenLight) : null,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? kSheetGreen : (isToday ? Colors.grey.shade400 : Colors.transparent)),
          ),
          child: Column(
            children: [
              Text(
                '$number',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: isToday || selected ? FontWeight.w900 : FontWeight.w500,
                  color: isToday ? kSheetGreenDark : AppColors.text,
                ),
              ),
              const SizedBox(height: 3),
              for (final k in CropWork.values)
                if (kinds.contains(k))
                  Container(
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 2),
                    decoration: BoxDecoration(color: k.color, borderRadius: BorderRadius.circular(2)),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cropRow(_Work w) {
    final listing = w.crop.listing;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SheetCard(
        padding: EdgeInsets.zero,
        child: Material(
          color: Colors.transparent,
          child: ListTile(
            leading: Text(w.crop.emoji, style: const TextStyle(fontSize: 26)),
            title: TrText(w.crop.name, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold)),
            subtitle: TrText(w.work.label, style: TextStyle(fontWeight: FontWeight.w600, color: w.work.color)),
            trailing: listing == null ? null : const Icon(Icons.chevron_right),
            onTap: listing == null ? null : () => widget.onOpenListing(listing, CropSection.calendar),
          ),
        ),
      ),
    );
  }
}
