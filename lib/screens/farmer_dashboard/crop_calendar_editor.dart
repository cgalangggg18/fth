import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';

import '../../services/listing_management_service.dart';
import '../../utils/crop_growth.dart';
import '../../widgets/crop_month_calendar.dart';
import '../../utils/crop_today.dart' show CropToday, CropWork, cropWorkSpans;
import '../../widgets/more_info.dart';
import 'crop_sheet_common.dart';
import 'crop_today_card.dart';
import 'job_dates_picker.dart';
import 'form_back_guard.dart';
import '../../localization/app_phrases.dart';

/// "Calendar" tab of the crop detail sheet: loads the listing's crop calendar
/// and lets the farmer edit it. Only changed keys are sent (PATCH).
///
/// Farmers rarely know the harvest date ahead of time, so the harvest dates
/// are estimated from the planting date and the crop's usual growing time
/// ([CropGrowth]); the farmer can still set exact dates.
class CropCalendarEditor extends StatefulWidget {
  final String listingId;

  /// Used to look up how long the crop usually takes to grow.
  final String cropName;

  /// Stages that already have a growth photo, for the "what to do next" tip.
  final Set<String> photoStages;

  /// Called with the saved calendar after a successful PATCH.
  final ValueChanged<ListingCalendar> onSaved;

  const CropCalendarEditor({
    super.key,
    required this.listingId,
    this.cropName = '',
    this.photoStages = const {},
    required this.onSaved,
  });

  @override
  State<CropCalendarEditor> createState() => _CropCalendarEditorState();
}

// API keys of the date fields, in the order they are shown.
const String _landPrepStart = 'land_preparation_start';
const String _landPrepEnd = 'land_preparation_end';
const String _plantingStart = 'planting_start';
const String _plantingEnd = 'planting_end';
const String _harvestStart = 'harvesting_start';
const String _harvestEnd = 'harvesting_end';
const String _deliveryDate = 'delivery_date';

const List<String> _dateKeys = [
  _landPrepStart,
  _landPrepEnd,
  _plantingStart,
  _plantingEnd,
  _harvestStart,
  _harvestEnd,
  _deliveryDate,
];

/// The farming steps in the order they happen: land preparation, then
/// planting, then harvest. Each date must be on or after every date set
/// before it (so harvest >= planting and land preparation <= planting).
const List<String> _stepOrder = [
  _landPrepStart,
  _landPrepEnd,
  _plantingStart,
  _plantingEnd,
  _harvestStart,
  _harvestEnd,
];

/// Each end date and the start date it needs.
const Map<String, String> _startOf = {
  _landPrepEnd: _landPrepStart,
  _plantingEnd: _plantingStart,
  _harvestEnd: _harvestStart,
};

bool _isHarvestKey(String key) => key == _harvestStart || key == _harvestEnd;

DateTime? _serverDate(ListingCalendar c, String key) {
  switch (key) {
    case _landPrepStart:
      return c.landPreparationStart;
    case _landPrepEnd:
      return c.landPreparationEnd;
    case _plantingStart:
      return c.plantingStart;
    case _plantingEnd:
      return c.plantingEnd;
    case _harvestStart:
      return c.harvestingStart;
    case _harvestEnd:
      return c.harvestingEnd;
    case _deliveryDate:
      return c.deliveryDate;
  }
  return null;
}

String _decimalText(double? v) {
  if (v == null) return '';
  return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

/// Whole calendar days from [from] to [to].
int _daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

DateTime _addDays(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

class _CropCalendarEditorState extends State<CropCalendarEditor> {
  final _formKey = GlobalKey<FormState>();
  final _expectedCtrl = TextEditingController();
  final _actualCtrl = TextEditingController();
  // Pre-orders are no longer shown; this only carries the saved value along.
  final _leadTimeCtrl = TextEditingController();
  final _packingCtrl = TextEditingController();

  /// Days from planting to harvest used for the estimate (not stored on the
  /// server; derived from the saved dates when both are set).
  final _daysToHarvestCtrl = TextEditingController();

  /// The crop's usual growing time, or null for unknown / tree crops.
  late final CropGrowth? _growth = CropGrowth.forCrop(widget.cropName);

  /// Mango, Grapes…: no days from planting, the farmer sets the harvest.
  late final bool _longLived = CropGrowth.isLongLived(widget.cropName);

  /// True when the farmer set the harvest dates themselves, so planting
  /// changes don't overwrite them.
  bool _harvestManual = false;

  bool _loading = true;
  String? _loadError;
  ListingCalendar? _server;

  final Map<String, DateTime?> _dates = {};
  Map<String, String> _dateErrors = const {};

  bool _saving = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _expectedCtrl.dispose();
    _actualCtrl.dispose();
    _leadTimeCtrl.dispose();
    _packingCtrl.dispose();
    _daysToHarvestCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // The first call comes from initState, where _loading is already true.
    if (!_loading) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    final result = await ListingManagementService.instance.fetchCalendar(widget.listingId);
    if (!mounted) return;
    final loaded = result.success && result.data != null;
    setState(() {
      _loading = false;
      if (loaded) {
        _server = result.data;
        _resetFormFrom(result.data!);
      } else {
        _loadError = result.message;
      }
    });
    // With a calendar already on screen the error state is not shown, so a
    // failed pull-to-refresh must still be reported.
    if (!loaded && _server != null) {
      showSheetSnack(context, 'Couldn\'t refresh the calendar. ${result.message}', error: true);
    }
  }

  /// Pull-to-refresh: never throw away edits the farmer has not saved.
  Future<void> _refresh() async {
    if (_saving) return;
    if (_isDirty) {
      showSheetSnack(context, 'Save or discard your changes first.', error: true);
      return;
    }
    await _load();
  }

  void _resetFormFrom(ListingCalendar c) {
    for (final key in _dateKeys) {
      _dates[key] = _serverDate(c, key);
    }
    _expectedCtrl.text = _decimalText(c.expectedQuantityKg);
    _actualCtrl.text = _decimalText(c.actualHarvestedKg);
    _leadTimeCtrl.text = c.preorderLeadTimeDays?.toString() ?? '';
    _packingCtrl.text = c.packingDurationDays?.toString() ?? '';

    // Saved planting + harvest dates already say how long the crop takes;
    // otherwise start from the crop's usual growing time.
    final planting = c.plantingStart;
    final harvest = c.harvestingStart;
    if (_longLived) {
      _daysToHarvestCtrl.text = '';
      _harvestManual = true;
    } else if (planting != null && harvest != null && harvest.isAfter(planting)) {
      _daysToHarvestCtrl.text = _daysBetween(planting, harvest).toString();
      _harvestManual = false;
    } else {
      _daysToHarvestCtrl.text = _growth?.typicalDays.toString() ?? '';
      // Harvest dates without a planting date can only have been set by hand.
      _harvestManual = harvest != null || c.harvestingEnd != null;
    }

    _saveError = null;
    // Saved dates may already break the rules (e.g. set on the website), so
    // show those problems right away instead of only when saving.
    _dateErrors = _validateDates();
  }

  int? get _daysToHarvest {
    final days = int.tryParse(_daysToHarvestCtrl.text.trim());
    return days != null && days > 0 && days <= 1000 ? days : null;
  }

  /// Fills the harvest dates from planting date + days to harvest, unless the
  /// farmer set them by hand. Call inside setState.
  void _applyHarvestEstimate() {
    if (_harvestManual || _longLived) return;
    final planting = _dates[_plantingStart];
    if (planting == null) {
      // Nothing to estimate from: drop the old estimate.
      _dates[_harvestStart] = null;
      _dates[_harvestEnd] = null;
      return;
    }
    final days = _daysToHarvest;
    if (days == null) return;
    final start = _addDays(planting, days);
    _dates[_harvestStart] = start;
    _dates[_harvestEnd] = _addDays(start, _growth?.harvestWindowDays ?? 7);
  }

  void _useEstimate() {
    if (_saving) return;
    setState(() {
      _harvestManual = false;
      _shownMonth = null;
      _applyHarvestEstimate();
      _dateErrors = _validateDates();
      _saveError = null;
    });
  }

  // --- change tracking -------------------------------------------------

  /// Keys whose value differs from the server copy, ready to PATCH. Numbers
  /// that do not parse are skipped (the form validator reports them).
  Map<String, dynamic> _changes() {
    final server = _server;
    if (server == null) return const {};
    final changes = <String, dynamic>{};

    for (final key in _dateKeys) {
      final before = _serverDate(server, key);
      final after = _dates[key];
      final beforeText = before == null ? null : apiDate(before);
      final afterText = after == null ? null : apiDate(after);
      if (beforeText != afterText) changes[key] = afterText;
    }

    void decimalField(String key, TextEditingController ctrl, double? before) {
      final text = ctrl.text.trim();
      if (text.isEmpty) {
        if (before != null) changes[key] = null;
        return;
      }
      final value = parseAmount(text);
      if (value == null) return;
      final afterText = value.toStringAsFixed(2);
      if (before == null || before.toStringAsFixed(2) != afterText) changes[key] = afterText;
    }

    void intField(String key, TextEditingController ctrl, int? before) {
      final text = ctrl.text.trim();
      if (text.isEmpty) {
        if (before != null) changes[key] = null;
        return;
      }
      final value = int.tryParse(text);
      if (value == null) return;
      if (value != before) changes[key] = value;
    }

    decimalField('expected_quantity_kg', _expectedCtrl, server.expectedQuantityKg);
    decimalField('actual_harvested_kg', _actualCtrl, server.actualHarvestedKg);
    intField('preorder_lead_time_days', _leadTimeCtrl, server.preorderLeadTimeDays);
    intField('packing_duration_days', _packingCtrl, server.packingDurationDays);
    return changes;
  }

  bool get _isDirty {
    final server = _server;
    if (server == null) return false;
    if (_changes().isNotEmpty) return true;
    // Text that does not parse still counts as an unsaved edit.
    bool differs(TextEditingController c, String original) => c.text.trim() != original;
    return differs(_expectedCtrl, _decimalText(server.expectedQuantityKg)) ||
        differs(_actualCtrl, _decimalText(server.actualHarvestedKg)) ||
        differs(_leadTimeCtrl, server.preorderLeadTimeDays?.toString() ?? '') ||
        differs(_packingCtrl, server.packingDurationDays?.toString() ?? '');
  }

  // --- validation ------------------------------------------------------

  DateTime get _today => dayOf(DateTime.now());

  /// The value of [key] saved on the server, or null.
  DateTime? _savedDate(String key) {
    final server = _server;
    return server == null ? null : _serverDate(server, key);
  }

  /// The latest date set for any step before [key], and that step's key.
  ({String key, DateTime date})? _latestEarlierStep(String key) {
    final index = _stepOrder.indexOf(key);
    ({String key, DateTime date})? latest;
    for (var i = 0; i < index; i++) {
      final date = _dates[_stepOrder[i]];
      if (date != null && (latest == null || date.isAfter(latest.date))) {
        latest = (key: _stepOrder[i], date: date);
      }
    }
    return latest;
  }

  /// First day the picker for [key] offers: not in the past (unless that
  /// date is already saved) and not before an earlier step.
  DateTime _firstDateFor(String key) => earliestCalendarDay(
        today: _today,
        saved: _savedDate(key),
        earlierSteps: [_latestEarlierStep(key)?.date],
      );

  /// Checks every date, also ones loaded from the server. Runs after each
  /// change and again on Save.
  Map<String, String> _validateDates() {
    final errors = <String, String>{};
    final today = _today;

    for (final key in _stepOrder) {
      final value = _dates[key];
      if (value == null) continue;

      // An end date needs its start date.
      final startKey = _startOf[key];
      if (startKey != null && _dates[startKey] == null) {
        errors[key] = 'Set the start date first.';
        continue;
      }

      // New dates can't be in the past. A date already saved in the past
      // (a crop that is already planted) may stay, but not move further back.
      final saved = _savedDate(key);
      if (value.isBefore(earliestCalendarDay(today: today, saved: saved))) {
        errors[key] = (saved != null && saved.isBefore(today))
            ? 'Not before ${formatSheetDate(saved)} (saved date).'
            : 'Can\'t be in the past.';
        continue;
      }

      // Steps in order: land preparation, then planting, then harvest.
      final earlier = _latestEarlierStep(key);
      if (earlier != null && value.isBefore(earlier.date)) {
        errors[key] = 'On or after ${formatSheetDate(earlier.date)} (${_labelFor(earlier.key).toLowerCase()}).';
        continue;
      }

      // The crop needs time to grow between planting and harvest.
      final planting = _dates[_plantingStart];
      final growth = _growth;
      if (key == _harvestStart &&
          planting != null &&
          dayOf(value).isBefore(earliestHarvestDay(widget.cropName, planting))) {
        errors[key] = _longLived
            ? 'Too soon after planting. If the tree is already grown, clear the planting dates.'
            : growth == null
                ? 'Must be after the planting day.'
                : 'Too soon. It usually takes ${growth.rangeLabel} after planting.';
      }
    }
    return errors;
  }

  String? _validateDaysToHarvest(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final parsed = int.tryParse(text);
    if (parsed == null) return 'Whole days only';
    if (parsed <= 0) return 'Must be more than 0';
    if (parsed > 1000) return 'That\'s too long';
    return null;
  }

  String? _validateDecimal(String? value, {required bool mustBePositive}) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final parsed = parseAmount(text);
    if (parsed == null) return 'Enter a number';
    // Saved with 2 decimals, so 0.001 would be stored as 0.00.
    if (mustBePositive && roundedToCents(parsed) <= 0) return 'Must be more than 0';
    if (parsed < 0) return 'Can\'t be negative';
    return null;
  }

  String? _validateDays(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final parsed = int.tryParse(text);
    if (parsed == null) return 'Whole days only';
    if (parsed < 0) return 'Can\'t be negative';
    return null;
  }

  // --- actions ---------------------------------------------------------

  /// Picks a job's first and last day on one calendar. [endKey] was tapped
  /// when [editEnd]: the next tap then changes only the last day.
  Future<void> _pickRange(String startKey, String endKey, {required bool editEnd}) async {
    if (_saving) return;
    final first = _firstDayToPick(startKey);
    final last = DateTime(first.year + 5, 12, 31);
    bool fits(DateTime? d) => d != null && !d.isBefore(first) && !d.isAfter(last);
    final start = fits(_dates[startKey]) ? _dates[startKey] : null;
    final end = start != null && fits(_dates[endKey]) && !_dates[endKey]!.isBefore(start) ? _dates[endKey] : null;

    final picked = await showJobDatesPicker(
      context,
      work: switch (startKey) {
        _landPrepStart => CropWork.landPreparation,
        _plantingStart => CropWork.planting,
        _ => CropWork.harvest,
      },
      firstDate: first,
      lastDate: last,
      start: start,
      end: end,
      editEnd: editEnd,
    );
    if (picked == null || !mounted) return;
    _applyRange(startKey, endKey, picked.start, picked.end);
  }

  /// The first day a job can start: not in the past, not before an earlier
  /// step, and for the harvest not before the crop can be ready.
  DateTime _firstDayToPick(String startKey) {
    final first = _firstDateFor(startKey);
    final planting = _dates[_plantingStart];
    if (startKey != _harvestStart || planting == null) return first;
    final ready = earliestHarvestDay(widget.cropName, planting);
    return ready.isAfter(first) ? ready : first;
  }

  /// Sets a job's first and last day, then the estimate and later steps that
  /// depend on it.
  void _applyRange(String startKey, String endKey, DateTime start, DateTime end) {
    String? notice;
    setState(() {
      _dates[startKey] = start;
      _dates[endKey] = end;
      if (startKey == _harvestStart) _harvestManual = true;
      if (startKey == _plantingStart) _applyHarvestEstimate();
      notice = _fixLaterDates(endKey);
      _dateErrors = _validateDates();
      _saveError = null;
      _shownMonth = null;
    });
    if (notice != null) showSheetSnack(context, notice!, error: true);
  }

  // --- the calendar on top ----------------------------------------------

  /// The month the farmer turned to; null follows the dates.
  DateTime? _shownMonth;

  /// The dates in the form, filled in on a month view right away: pick the
  /// planting date and the estimated harvest shows, before saving.
  Widget _dateCalendar() {
    final spans = cropWorkSpans(_calendarFromForm());
    final planting = spans.where((s) => s.work == CropWork.planting).firstOrNull;
    final harvest = spans.where((s) => s.work == CropWork.harvest).firstOrNull;
    final at = _shownMonth ?? harvest?.start ?? spans.lastOrNull?.start ?? _today;

    // Between the last planting day and the first harvest day.
    final growStart = planting == null ? null : _addDays(planting.end, 1);
    final growEnd = harvest == null ? null : _addDays(harvest.start, -1);
    final growing = !_longLived && growStart != null && growEnd != null && !growEnd.isBefore(growStart);

    Widget row(String label, Color color, DateTime start, DateTime end, {bool estimate = false}) => InkWell(
          borderRadius: BorderRadius.circular(10),
          // Turns the calendar to that job's month.
          onTap: () => setState(() => _shownMonth = DateTime(start.year, start.month)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 8,
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TrText(
                                estimate ? 'Estimated harvest' : label,
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: AppColors.text),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SpanWhen(start: start, end: end, color: color),
                          ],
                        ),
                        const SizedBox(height: 4),
                        SpanDates(start: start, end: end),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

    return SheetCard(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CropMonthCalendar(
            month: DateTime(at.year, at.month),
            spans: spans,
            onMonth: (month) => setState(() => _shownMonth = month),
          ),
          const SizedBox(height: 8),
          if (spans.isEmpty)
            Padding(
              padding: const EdgeInsets.all(6),
              child: TrText(
                _longLived
                    ? 'Pick the harvest dates below to fill in this calendar.'
                    : 'Pick the planting dates below. The estimated harvest fills in here.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textMuted),
              ),
            ),
          for (final s in spans) ...[
            if (s.work == CropWork.harvest && growing) row('Growing', const Color(0xFF81C784), growStart, growEnd),
            row(s.work.label, s.work.color, s.start, s.end,
                estimate: s.work == CropWork.harvest && !_harvestManual && !_longLived),
          ],
        ],
      ),
    );
  }

  /// Sets (or with null clears) the date for [key], keeps the later steps
  /// valid and re-checks every date. Tells the farmer when a later date had
  /// to change.
  void _setDate(String key, DateTime? value) {
    String? notice;
    setState(() {
      _dates[key] = value;
      if (_isHarvestKey(key)) _harvestManual = true;
      if (key == _plantingStart) {
        // Most fields are planted in a day; the farmer can move the end.
        _dates[_plantingEnd] = value == null ? null : (_dates[_plantingEnd] ?? value);
        _applyHarvestEstimate();
      }
      if (value != null) notice = _fixLaterDates(key);
      _dateErrors = _validateDates();
      _saveError = null;
    });
    final message = notice;
    if (message != null) showSheetSnack(context, message, error: true);
  }

  /// After [changedKey] changed, a later step that now comes before an
  /// earlier one is re-estimated (harvest) or cleared, so an invalid pair is
  /// never kept silently. Returns a message for the farmer, or null when
  /// nothing had to change. Call inside setState.
  String? _fixLaterDates(String changedKey) {
    final from = _stepOrder.indexOf(changedKey);
    if (from < 0) return null;
    final later = _stepOrder.sublist(from + 1);
    final before = {for (final key in later) key: _dates[key]};

    for (final key in later) {
      final value = _dates[key];
      final earlier = _latestEarlierStep(key);
      if (value == null || earlier == null || !value.isBefore(earlier.date)) continue;
      // Harvest dates the farmer typed in: try the estimate from the new
      // planting date first (not when the farmer is editing harvest itself).
      if (_isHarvestKey(key) && _harvestManual && !_longLived && !_isHarvestKey(changedKey)) {
        _harvestManual = false;
        _applyHarvestEstimate();
        final again = _dates[key];
        if (again != null && !again.isBefore(earlier.date)) continue;
      }
      _dates[key] = null;
    }
    // An estimate based on a planting date that was just cleared is dropped.
    if (before[_plantingStart] != null && _dates[_plantingStart] == null) _applyHarvestEstimate();

    final cleared = [
      for (final key in later)
        if (before[key] != null && _dates[key] == null) _labelFor(key),
    ];
    final moved = [
      for (final key in later)
        if (before[key] != null && _dates[key] != null && _dates[key] != before[key]) _labelFor(key),
    ];
    if (cleared.isEmpty && moved.isEmpty) return null;

    String were(List<String> labels) => '${labels.join(', ')} ${labels.length == 1 ? 'was' : 'were'}';
    final what = [
      if (cleared.isNotEmpty) '${were(cleared)} cleared',
      if (moved.isNotEmpty) '${were(moved)} re-estimated',
    ].join(' and ');
    final they = cleared.length + moved.length == 1 ? 'it' : 'they';
    return '$what: $they came before the new ${_labelFor(changedKey).toLowerCase()}. Check before saving.';
  }

  // --- one-tap buttons --------------------------------------------------

  bool _reached(String key) {
    final date = _dates[key];
    return date != null && !dayOf(date).isAfter(_today);
  }

  /// Not planted yet, and no land preparation still to start.
  /// Not for trees and vines: they were usually planted years ago.
  bool get _canSayPlanted =>
      !_longLived &&
      !_reached(_plantingStart) &&
      !_reached(_harvestStart) &&
      (_dates[_landPrepStart] == null || _reached(_landPrepStart));

  /// Planted, planting is over, and the harvest has not started.
  bool get _canSayHarvesting =>
      (_reached(_plantingStart) || (_longLived && _dates[_plantingStart] == null)) &&
      (_dates[_plantingEnd] == null || _reached(_plantingEnd)) &&
      !_reached(_harvestStart);

  /// Puts today in as the planting or harvest start. Later dates that still
  /// fit are kept.
  void _applyQuick({required bool harvesting}) {
    final today = _today;
    bool missingOrBefore(String key) => _dates[key] == null || _dates[key]!.isBefore(today);
    if (harvesting) {
      _dates[_harvestStart] = today;
      if (missingOrBefore(_harvestEnd)) _dates[_harvestEnd] = _addDays(today, _growth?.harvestWindowDays ?? 7);
      _harvestManual = true;
      return;
    }
    final landEnd = _dates[_landPrepEnd];
    if (landEnd != null && landEnd.isAfter(today)) _dates[_landPrepEnd] = today;
    _dates[_plantingStart] = today;
    if (missingOrBefore(_plantingEnd)) _dates[_plantingEnd] = today;
    _applyHarvestEstimate();
  }

  /// "I planted today" / "I started harvesting today": shows the dates it
  /// will set, then saves them.
  Future<void> _quickSave({required bool harvesting}) async {
    final server = _server;
    if (server == null || _saving) return;
    // Work the dates out first, to show them and to check the rules.
    _applyQuick(harvesting: harvesting);
    final errors = _validateDates();
    final start = _dates[_harvestStart];
    final end = _dates[_harvestEnd];
    _resetFormFrom(server);
    if (errors.isNotEmpty) {
      final e = errors.entries.first;
      showSheetSnack(context, '${_labelFor(e.key)}: ${e.value}', error: true);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: TrText(harvesting ? 'Started harvesting today?' : 'Planted today?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (start != null)
              TrText(
                harvesting ? 'Harvest: {dates}' : 'Estimated harvest: {dates}',
                values: {
                  'dates': end == null || end == start
                      ? formatSheetDate(start)
                      : '${formatSheetDate(start)} – ${formatSheetDate(end)}',
                },
              ),
            if (harvesting) ...[
              const SizedBox(height: 8),
              const TrText('Buyers will see this crop as On sale instead of Pre-order.'),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kSheetGreen, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const TrText('Yes, save'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || _saving) return;
    setState(() {
      _applyQuick(harvesting: harvesting);
      _dateErrors = _validateDates();
    });
    await _save();
    // The error banner is at the bottom of the form; say it here too.
    if (mounted && _saveError != null) showSheetSnack(context, _saveError!, error: true);
  }

  String _labelFor(String key) {
    switch (key) {
      case _landPrepStart:
        return 'Land prep start';
      case _landPrepEnd:
        return 'Land prep end';
      case _plantingStart:
        return 'Planting start';
      case _plantingEnd:
        return 'Planting end';
      case _harvestStart:
        return 'Harvest start';
      case _harvestEnd:
        return 'Harvest end';
      case _deliveryDate:
        return 'Delivery date';
    }
    return key;
  }

  void _clearDate(String key) {
    if (_saving) return;
    _setDate(key, null);
  }

  void _discard() {
    final server = _server;
    if (server == null || _saving) return;
    FocusScope.of(context).unfocus();
    setState(() => _resetFormFrom(server));
  }

  ListingCalendar _calendarFromForm() {
    int? intOf(TextEditingController c) => c.text.trim().isEmpty ? null : int.tryParse(c.text.trim());
    double? decimalOf(TextEditingController c) => c.text.trim().isEmpty ? null : parseAmount(c.text);
    return ListingCalendar(
      calendarId: _server?.calendarId,
      landPreparationStart: _dates[_landPrepStart],
      landPreparationEnd: _dates[_landPrepEnd],
      plantingStart: _dates[_plantingStart],
      plantingEnd: _dates[_plantingEnd],
      harvestingStart: _dates[_harvestStart],
      harvestingEnd: _dates[_harvestEnd],
      packingDurationDays: intOf(_packingCtrl),
      expectedQuantityKg: decimalOf(_expectedCtrl),
      actualHarvestedKg: decimalOf(_actualCtrl),
      preorderLeadTimeDays: intOf(_leadTimeCtrl),
      deliveryDate: _dates[_deliveryDate],
    );
  }

  Future<void> _save() async {
    if (_saving || _server == null) return;
    FocusScope.of(context).unfocus();

    final formOk = _formKey.currentState?.validate() ?? false;
    final dateErrors = _validateDates();
    final hiddenErrors = dateErrors.containsKey(_landPrepStart) || dateErrors.containsKey(_landPrepEnd);
    setState(() {
      _dateErrors = dateErrors;
      // The land-preparation fields sit in a collapsible section, so say
      // where the problem is instead of letting Save do nothing visible.
      _saveError = dateErrors.isEmpty
          ? null
          : hiddenErrors
              ? 'Fix the dates in red (Land preparation too).'
              : 'Fix the dates in red.';
    });
    if (!formOk || dateErrors.isNotEmpty) return;

    // A field inside the collapsed section is not built, so its validator
    // did not run; _changes() would silently skip its text and the reset
    // after saving would erase it.
    bool unreadable(TextEditingController c, {required bool decimal}) {
      final t = c.text.trim();
      return t.isNotEmpty && (decimal ? parseAmount(t) == null : int.tryParse(t) == null);
    }
    if (unreadable(_expectedCtrl, decimal: true) ||
        unreadable(_actualCtrl, decimal: true) ||
        unreadable(_leadTimeCtrl, decimal: false) ||
        unreadable(_packingCtrl, decimal: false)) {
      setState(() => _saveError = 'Use numbers only (whole days for packing).');
      return;
    }

    final changes = _changes();
    if (changes.isEmpty) {
      // Only the formatting differs (e.g. "120.0" vs "120"): nothing to send,
      // so show the saved values again rather than leave Save enabled.
      setState(() => _resetFormFrom(_server!));
      return;
    }

    setState(() => _saving = true);
    final result = await ListingManagementService.instance.updateCalendar(widget.listingId, changes);
    if (!mounted) return;

    if (!result.success) {
      setState(() {
        _saving = false;
        _saveError = result.message;
      });
      return;
    }

    // Use the server's copy when the reply carried the full calendar;
    // otherwise re-read it, and as a last resort keep what was just saved.
    ListingCalendar? saved = result.data;
    if (saved == null || saved.calendarId == null) {
      final again = await ListingManagementService.instance.fetchCalendar(widget.listingId);
      if (!mounted) return;
      saved = again.success ? again.data : null;
    }
    saved ??= _calendarFromForm();

    setState(() {
      _saving = false;
      _server = saved;
      _resetFormFrom(saved!);
    });
    widget.onSaved(saved);
    showSheetSnack(context, result.message.isEmpty ? 'Crop calendar saved.' : result.message);
  }

  // --- UI --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final List<Widget> children;
    if (_loading && _server == null) {
      children = const [
        SizedBox(height: 80),
        Center(child: CircularProgressIndicator(color: kSheetGreen)),
        SizedBox(height: 12),
        Center(child: TrText('Loading crop calendar…', style: TextStyle(color: Colors.grey))),
      ];
    } else if (_server == null) {
      children = [
        const SizedBox(height: 24),
        SheetErrorState(message: _loadError ?? 'Couldn\'t load the crop calendar.', onRetry: _load),
      ];
    } else {
      children = _buildForm();
    }

    // Closing the crop sheet (Back, X or a tap outside) asks first when the
    // calendar has unsaved changes, even from another tab.
    return FormBackGuard(
      saving: _saving,
      hasChanges: () => _isDirty,
      child: RefreshIndicator(
        color: kSheetGreen,
        onRefresh: _refresh,
        child: Form(
          key: _formKey,
          onChanged: () => setState(() => _saveError = null),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: children,
          ),
        ),
      ),
    );
  }

  List<Widget> _buildForm() {
    final dirty = _isDirty;
    final server = _server!;

    return [
      if (_loading) const LinearProgressIndicator(color: kSheetGreen, minHeight: 2),
      // Where the crop is today. The quick buttons save right away, so they
      // hide while there are unsaved changes.
      CropTodayCard(
        today: CropToday.of(server, photoStages: widget.photoStages),
        onPlanted: !dirty && !_saving && _canSayPlanted ? () => _quickSave(harvesting: false) : null,
        onHarvesting: !dirty && !_saving && _canSayHarvesting ? () => _quickSave(harvesting: true) : null,
      ),
      const SizedBox(height: 10),
      _dateCalendar(),
      const SizedBox(height: 10),
      const MoreInfo(
        summary: 'How the calendar works',
        details: [
          'Pre-order until harvest, then On sale.',
          'A Harvesting photo puts it On sale right away.',
          'Fill in from top to bottom. No past dates.',
        ],
      ),
      const SizedBox(height: 18),
      // Step by step, in the order the work happens.
      SheetStepHeader(1, 'Land preparation', optional: true,
          done: _dates[_landPrepStart] != null && _dates[_landPrepEnd] != null),
      _stepCard([
        _stepNote('Clearing and plowing. Skip if the land is ready.'),
        _datePair(_landPrepStart, _landPrepEnd),
      ]),
      SheetStepHeader(2, 'Planting', done: _dates[_plantingStart] != null && _dates[_plantingEnd] != null),
      _stepCard([
        _stepNote(_longLived ? 'Only for a newly planted tree. Leave this empty if it already bears fruit.' : 'Pick the start. The harvest fills in by itself.'),
        _datePair(_plantingStart, _plantingEnd),
      ]),
      SheetStepHeader(3, 'Harvest', done: _dates[_harvestStart] != null),
      _stepCard([
      ..._harvestEstimate(),
      const SizedBox(height: 14),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _numberField(
              controller: _expectedCtrl,
              label: 'Estimated yield (optional)',
              suffix: 'kg',
              decimal: true,
              validator: (v) => _validateDecimal(v, mustBePositive: true),
            ),
          ),
          // Only once the harvest has begun (or a figure is already saved).
          if (_harvestHasStarted || server.actualHarvestedKg != null) ...[
            const SizedBox(width: 12),
            Expanded(
              child: _numberField(
                controller: _actualCtrl,
                label: 'Actual harvested',
                suffix: 'kg',
                decimal: true,
                validator: (v) => _validateDecimal(v, mustBePositive: false),
              ),
            ),
          ],
        ],
      ),
      ]),
      SheetStepHeader(4, 'Packing', optional: true, done: _packingCtrl.text.trim().isNotEmpty),
      _stepCard(
        last: true,
        [
          _stepNote('Days to sort and pack after harvest.'),
          _numberField(
            controller: _packingCtrl,
            label: 'Packing duration',
            suffix: 'days',
            decimal: false,
            validator: _validateDays,
            // Updates the step's check mark while typing.
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      if (_saveError != null) ...[
        const SizedBox(height: 12),
        FormErrorBanner(_saveError!),
      ],
      const SizedBox(height: 16),
      Row(
        children: [
          if (dirty) ...[
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : _discard,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.ink(Colors.grey.shade800),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const TrText('Discard'),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            flex: 2,
            child: ElevatedButton(
              onPressed: (_saving || !dirty) ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: kSheetGreen,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _saving
                  ? const ButtonSpinner()
                  : TrText(dirty ? 'Save calendar' : 'No unsaved changes',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    ];
  }

  bool get _harvestHasStarted {
    final start = _dates[_harvestStart];
    return start != null && !start.isAfter(DateTime.now());
  }

  /// Estimated harvest from planting date + usual growing days, with a way
  /// to set exact dates for farmers who know them.
  List<Widget> _harvestEstimate() {
    final planting = _dates[_plantingStart];
    final start = _dates[_harvestStart];
    final end = _dates[_harvestEnd];
    final growth = _growth;
    final crop = context.cropName(widget.cropName.trim());

    final String headline;
    if (start != null) {
      headline = end != null && end != start
          ? '${formatSheetDate(start)} – ${formatSheetDate(end)}'
          : formatSheetDate(start);
    } else if (_longLived) {
      headline = 'Set your harvest dates';
    } else if (planting == null) {
      headline = 'Set the planting date first';
    } else {
      headline = 'Enter the days to harvest';
    }

    final String caption;
    if (_longLived) {
      caption = 'This crop is harvested for many years, so it is not counted from planting.';
    } else if (_harvestManual) {
      caption = 'Your own harvest dates.';
    } else if (planting == null) {
      caption = 'Estimated from your planting date.';
    } else if (growth != null) {
      caption = context.trf('{crop} is usually ready {days} after planting.',
          {'crop': crop.isEmpty ? context.tr('This crop') : crop, 'days': growth.rangeLabel});
    } else {
      caption = 'Days from planting to harvest?';
    }

    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.event_available, color: kSheetGreen),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TrText(
                  _harvestManual ? 'Harvest dates' : 'Estimated harvest',
                  style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700)),
                ),
                const SizedBox(height: 2),
                TrText(
                  headline,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: start != null ? kSheetGreenDark : AppColors.ink(Colors.grey.shade600),
                  ),
                ),
                const SizedBox(height: 4),
                TrText(caption, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700))),
                // The exact-date fields may be folded away, so say which date is wrong.
                for (final key in const [_harvestStart, _harvestEnd])
                  if (_dateErrors[key] != null) ...[
                    const SizedBox(height: 4),
                    TrText(
                      '${_labelFor(key)}: ${_dateErrors[key]}',
                      style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.red.shade700)),
                    ),
                  ],
              ],
            ),
          ),
        ],
      ),
      // Planted already, with no harvest saved: one tap fills it in.
      if (start == null && planting != null && _daysToHarvest != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _saving ? null : _useEstimate,
            icon: const Icon(Icons.auto_fix_high, size: 18),
            label: const TrText('Fill in the harvest dates'),
            style: TextButton.styleFrom(foregroundColor: kSheetGreenDark),
          ),
        ),
      if (!_harvestManual && !_longLived) ...[
        const SizedBox(height: 12),
        _numberField(
          controller: _daysToHarvestCtrl,
          label: 'Days from planting to harvest',
          suffix: 'days',
          decimal: false,
          validator: _validateDaysToHarvest,
          onChanged: (_) => setState(() {
            _shownMonth = null;
            _applyHarvestEstimate();
            _dateErrors = _validateDates();
          }),
        ),
      ],
      Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: ValueKey('harvest-exact-$_harvestManual'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(top: 8, bottom: 4),
          iconColor: kSheetGreenDark,
          collapsedIconColor: kSheetGreenDark,
          initiallyExpanded: _harvestManual,
          title: const TrText(
            'I know the exact harvest dates',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kSheetGreenDark),
          ),
          children: [
            _datePair(_harvestStart, _harvestEnd),
            if (_harvestManual && start != null && planting != null && _daysToHarvest != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _saving ? null : _useEstimate,
                  icon: const Icon(Icons.auto_fix_high, size: 16),
                  label: const TrText('Use the estimate instead'),
                  style: TextButton.styleFrom(foregroundColor: kSheetGreenDark),
                ),
              ),
          ],
        ),
      ),
    ];
  }

  /// A step's fields, in the same white card as the Pricing steps.
  Widget _stepCard(List<Widget> children, {bool last = false}) => SheetStepBody(
        last: last,
        children: [
          SheetCard(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ],
      );

  /// One short line above a step's fields.
  Widget _stepNote(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TrText(text, style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.grey.shade700))),
      );

  /// Start and end side by side, or one under the other when a date would
  /// not fit (small phone or large text).
  Widget _datePair(String startKey, String endKey) {
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < MediaQuery.textScalerOf(context).scale(270)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _dateTile(startKey, startKey, endKey),
              const SizedBox(height: 14),
              _dateTile(endKey, startKey, endKey),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _dateTile(startKey, startKey, endKey)),
            const SizedBox(width: 10),
            Expanded(child: _dateTile(endKey, startKey, endKey)),
          ],
        );
      },
    );
  }

  /// Tapping either box opens one calendar for both dates.
  Widget _dateTile(String key, String startKey, String endKey) {
    final value = _dates[key];
    final label = _labelFor(key);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _saving ? null : () => _pickRange(startKey, endKey, editEnd: key == endKey),
      child: InputDecorator(
        isEmpty: false,
        decoration: InputDecoration(
          labelText: label,
          errorText: _dateErrors[key],
          errorMaxLines: 3,
          isDense: true,
          contentPadding: const EdgeInsets.fromLTRB(10, 14, 0, 14),
          suffixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 40),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          suffixIcon: value == null
              ? const Icon(Icons.calendar_month, color: kSheetGreen, size: 20)
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close, size: 18),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 40),
                  onPressed: _saving ? null : () => _clearDate(key),
                ),
        ),
        child: TrText(
          value == null ? 'Not set' : formatSheetDate(value),
          style: TextStyle(
            fontSize: 14,
            color: value == null ? Colors.grey.shade500 : AppColors.text,
            fontWeight: value == null ? FontWeight.normal : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _numberField({
    required TextEditingController controller,
    required String label,
    required String suffix,
    required bool decimal,
    required FormFieldValidator<String> validator,
    ValueChanged<String>? onChanged,
  }) {
    return TextFormField(
      controller: controller,
      enabled: !_saving,
      onChanged: onChanged,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      validator: validator,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      // Same look as the date fields.
      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.text),
      decoration: InputDecoration(
        labelText: label,
        hintText: 'Not set',
        suffixText: suffix,
        errorMaxLines: 2,
        isDense: true,
        contentPadding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
