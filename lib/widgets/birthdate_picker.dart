import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:farmm/theme/app_theme.dart';
import '../localization/app_phrases.dart';
import '../utils/age_validator.dart';

/// A birthday picker: three scroll wheels, Month, Day and Year, in a sheet
/// from the bottom. The calendar's header only switches the year, so
/// reaching a birth month decades back took many taps. Only 18+ birthdates
/// can be chosen. [current] is the field's "YYYY-MM-DD" text. Null when
/// cancelled.
Future<DateTime?> showBirthdatePicker(BuildContext context, {String? current, required Color accent}) {
  return showModalBottomSheet<DateTime>(
    context: context,
    // Taller than half the screen when needed (wheels + buttons), and it
    // scrolls on small phones or with large text.
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _BirthdateSheet(initial: AgeValidator.parse(current), accent: accent),
  );
}

class _BirthdateSheet extends StatefulWidget {
  final DateTime? initial;
  final Color accent;
  const _BirthdateSheet({required this.initial, required this.accent});

  @override
  State<_BirthdateSheet> createState() => _BirthdateSheetState();
}

class _BirthdateSheetState extends State<_BirthdateSheet> {
  static const double _rowHeight = 44;

  late final DateTime _latest = AgeValidator.latestAllowedBirthDate();
  late final List<int> _years = [
    for (var y = _latest.year; y >= AgeValidator.earliestBirthDate.year; y--) y,
  ];

  // Starts on the saved birthday, else on someone about 30 years old.
  late int _month = widget.initial?.month ?? 1;
  late int _day = widget.initial?.day ?? 1;
  late int _year = widget.initial?.year ?? (_latest.year - 12);

  late final FixedExtentScrollController _monthCtl = FixedExtentScrollController(initialItem: _month - 1);
  late final FixedExtentScrollController _dayCtl = FixedExtentScrollController(initialItem: _day - 1);
  late final FixedExtentScrollController _yearCtl = FixedExtentScrollController(
    initialItem: _years.indexOf(_year).clamp(0, _years.length - 1),
  );

  @override
  void dispose() {
    _monthCtl.dispose();
    _dayCtl.dispose();
    _yearCtl.dispose();
    super.dispose();
  }

  int get _daysInMonth => DateTime(_year, _month + 1, 0).day;
  DateTime get _chosen => DateTime(_year, _month, _day.clamp(1, _daysInMonth));
  bool get _tooYoung => _chosen.isAfter(_latest);

  /// Keeps the day inside the month (Jan 31 then February is Feb 28).
  void _fitDay() {
    if (_day > _daysInMonth) {
      _day = _daysInMonth;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_dayCtl.hasClients) _dayCtl.jumpToItem(_day - 1);
      });
    }
  }

  Widget _wheel({
    required String label,
    required FixedExtentScrollController controller,
    required int count,
    required String Function(int index) text,
    required ValueChanged<int> onSelected,
    int flex = 1,
  }) {
    return Expanded(
      flex: flex,
      child: Column(
        children: [
          TrText(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
          const SizedBox(height: 6),
          SizedBox(
            height: _rowHeight * 5,
            child: CupertinoPicker.builder(
              scrollController: controller,
              itemExtent: _rowHeight,
              childCount: count,
              useMagnifier: true,
              magnification: 1.1,
              // The chosen row: a soft band in the role's colour.
              selectionOverlay: Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: widget.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onSelectedItemChanged: (i) => setState(() => onSelected(i)),
              itemBuilder: (context, i) => Center(
                child: Text(
                  text(i),
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontSize: 19, color: AppColors.text),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final monthName = DateFormat('MMMM');
    final age = AgeValidator.ageOn(_chosen);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 14),
            TrText(
              'Date of birth',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.text),
            ),
            const SizedBox(height: 4),
            TrText(
              'You must be at least {age} years old',
              values: {'age': AgeValidator.minimumAge},
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _wheel(
                  label: 'Month',
                  flex: 3,
                  controller: _monthCtl,
                  count: 12,
                  text: (i) => context.tr(monthName.format(DateTime(2000, i + 1))),
                  onSelected: (i) {
                    _month = i + 1;
                    _fitDay();
                  },
                ),
                _wheel(
                  label: 'Day',
                  flex: 2,
                  controller: _dayCtl,
                  count: _daysInMonth,
                  text: (i) => '${i + 1}',
                  onSelected: (i) => _day = i + 1,
                ),
                _wheel(
                  label: 'Year',
                  flex: 2,
                  controller: _yearCtl,
                  count: _years.length,
                  text: (i) => '${_years[i]}',
                  onSelected: (i) {
                    _year = _years[i];
                    _fitDay();
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            // What will be saved, or why it can't be.
            Semantics(
              liveRegion: true,
              child: _tooYoung
                  ? TrText(
                      'You must be at least {age} years old.',
                      values: {'age': AgeValidator.minimumAge},
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.w600),
                    )
                  : TrText(
                      '{date} • {age} years old',
                      values: {
                        'date': '${context.tr(monthName.format(_chosen))} ${_chosen.day}, ${_chosen.year}',
                        'age': age,
                      },
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.w600, color: widget.accent),
                    ),
            ),
            const SizedBox(height: 14),
            ElevatedButton(
              onPressed: _tooYoung ? null : () => Navigator.pop(context, _chosen),
              style: ElevatedButton.styleFrom(
                backgroundColor: widget.accent,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const TrText('OK', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: TrText('Cancel', style: TextStyle(color: AppColors.textMuted, fontSize: 15)),
            ),
          ],
        ),
      ),
    );
  }
}
