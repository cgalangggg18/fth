import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../localization/app_phrases.dart';
import '../../utils/crop_growth.dart' show dayOf;
import '../../utils/crop_today.dart';
import '../../widgets/crop_month_calendar.dart';

/// Asks for a job's first and last day on one calendar, or typed with the
/// pencil. Null when cancelled. [editEnd]: the "end" box was tapped, so the
/// next tap changes the last day.
Future<DateTimeRange?> showJobDatesPicker(
  BuildContext context, {
  required CropWork work,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTime? start,
  DateTime? end,
  bool editEnd = false,
}) =>
    showModalBottomSheet<DateTimeRange>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (_) => JobDatesPicker(
        work: work,
        firstDate: firstDate,
        lastDate: lastDate,
        start: start,
        end: end,
        editEnd: editEnd,
      ),
    );

class JobDatesPicker extends StatefulWidget {
  final CropWork work;
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime? start;
  final DateTime? end;
  final bool editEnd;

  const JobDatesPicker({
    super.key,
    required this.work,
    required this.firstDate,
    required this.lastDate,
    this.start,
    this.end,
    this.editEnd = false,
  });

  @override
  State<JobDatesPicker> createState() => _JobDatesPickerState();
}

class _JobDatesPickerState extends State<JobDatesPicker> {
  static final DateFormat _short = DateFormat('EEE, MMM d');

  final GlobalKey<FormState> _form = GlobalKey<FormState>();

  late DateTime? _start = widget.start;
  late DateTime? _end = widget.end;

  /// Which box the next tap fills.
  late bool _onEnd = widget.editEnd && widget.start != null;

  late DateTime _month = _monthOf((_onEnd ? _end : null) ?? _start ?? widget.firstDate);

  bool _typing = false;
  String? _error;

  static DateTime _monthOf(DateTime d) => DateTime(d.year, d.month);

  bool _allowed(DateTime day) => !day.isBefore(widget.firstDate) && !day.isAfter(widget.lastDate);

  void _tap(DateTime day) {
    if (!_allowed(day)) {
      setState(() => _error = context.trf('The first day you can pick is {date}.', {'date': _short.format(widget.firstDate)}));
      return;
    }
    setState(() {
      _error = null;
      final start = _start, end = _end;
      if (!_onEnd || start == null) {
        _start = day;
        // A last day that still fits is kept.
        if (end != null && end.isBefore(day)) _end = null;
        _onEnd = true;
      } else if (day.isBefore(start)) {
        // Tapped backwards: the two days are put in order, none is lost.
        _start = day;
        _end = end ?? start;
      } else {
        _end = day;
      }
    });
  }

  void _toggleTyping() {
    FocusScope.of(context).unfocus();
    setState(() {
      _typing = !_typing;
      _error = null;
    });
  }

  void _done() {
    var start = _start;
    var end = _end;
    if (_typing) {
      final form = _form.currentState;
      if (form == null || !form.validate()) return;
      _typedStart = null;
      _typedEnd = null;
      form.save();
      start = _typedStart;
      end = _typedEnd;
    }
    if (start == null) return;
    // Only one day chosen: a one-day job.
    final last = end ?? start;
    if (last.isBefore(start)) {
      setState(() => _error = context.tr('The last day can\'t be before the first day.'));
      return;
    }
    Navigator.pop(context, DateTimeRange(start: dayOf(start), end: dayOf(last)));
  }

  DateTime? _typedStart;
  DateTime? _typedEnd;

  @override
  Widget build(BuildContext context) {
    final color = widget.work.color;
    final start = _start;
    final end = _end;
    final days = start == null || end == null ? 0 : daysInSpan(start, end);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TrText(
                  widget.work.label,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color),
                ),
              ),
              IconButton(
                tooltip: context.tr(_typing ? 'Pick on the calendar' : 'Type the dates'),
                onPressed: _toggleTyping,
                icon: Icon(_typing ? Icons.calendar_month : Icons.edit_outlined, color: color),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (_typing)
            _typedFields()
          else ...[
            Row(
              children: [
                Expanded(child: _box('First day', start, active: !_onEnd, onTap: () => _edit(end: false))),
                const SizedBox(width: 10),
                TrText('until', style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
                const SizedBox(width: 10),
                Expanded(child: _box('Last day', end, active: _onEnd, onTap: () => _edit(end: true))),
              ],
            ),
            const SizedBox(height: 8),
            _hint(days, color),
            CropMonthCalendar(
              month: _month,
              showLegend: false,
              firstDay: widget.firstDate,
              spans: [if (start != null) (work: widget.work, start: start, end: end ?? start)],
              onMonth: (month) => setState(() => _month = month),
              onDay: _tap,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(fontSize: 13, color: Colors.red.shade700)),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: color,
                    side: BorderSide(color: color),
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const TrText('Cancel'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: _typing || start != null ? _done : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: color,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const TrText('Use these dates', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Chooses which day the next tap changes, and shows its month.
  void _edit({required bool end}) => setState(() {
        _onEnd = end && _start != null;
        final date = _onEnd ? (_end ?? _start) : _start;
        if (date != null) _month = _monthOf(date);
        _error = null;
      });

  Widget _hint(int days, Color color) {
    final style = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color);
    if (_start == null) return TrText('Tap the first day.', textAlign: TextAlign.center, style: style);
    if (_end == null) {
      return TrText('Now tap the last day. Only one day? You\'re done.', textAlign: TextAlign.center, style: style);
    }
    if (days == 1) return TrText('1 day', textAlign: TextAlign.center, style: style);
    return TrText('{n} days', values: {'n': days}, textAlign: TextAlign.center, style: style);
  }

  Widget _box(String label, DateTime? date, {required bool active, required VoidCallback onTap}) {
    final work = widget.work;
    return Semantics(
      button: true,
      selected: active,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: active ? work.band.withValues(alpha: 0.45) : null,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: active ? work.color : Colors.grey.shade400, width: active ? 2 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TrText(label, style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              const SizedBox(height: 2),
              if (date == null)
                TrText('Tap a day', style: TextStyle(fontSize: 15, color: AppColors.textMuted))
              else
                Text(
                  _short.format(date),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.text),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _typedFields() => Form(
        key: _form,
        child: Column(
          children: [
            const SizedBox(height: 8),
            InputDatePickerFormField(
              initialDate: _start,
              firstDate: widget.firstDate,
              lastDate: widget.lastDate,
              fieldLabelText: context.tr('First day'),
              onDateSaved: (d) => _typedStart = d,
            ),
            const SizedBox(height: 14),
            InputDatePickerFormField(
              initialDate: _end,
              firstDate: widget.firstDate,
              lastDate: widget.lastDate,
              acceptEmptyDate: true,
              fieldLabelText: context.tr('Last day'),
              onDateSaved: (d) => _typedEnd = d,
            ),
          ],
        ),
      );
}
