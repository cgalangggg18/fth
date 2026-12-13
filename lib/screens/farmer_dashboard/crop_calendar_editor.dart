import 'package:flutter/material.dart';

import '../../services/listing_management_service.dart';
import 'crop_sheet_common.dart';

/// "Calendar" tab of the crop detail sheet: loads the listing's crop calendar
/// and lets the farmer edit it. Only changed keys are sent (PATCH).
class CropCalendarEditor extends StatefulWidget {
  final String listingId;

  /// Called with the saved calendar after a successful PATCH.
  final ValueChanged<ListingCalendar> onSaved;

  const CropCalendarEditor({super.key, required this.listingId, required this.onSaved});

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

class _CropCalendarEditorState extends State<CropCalendarEditor> {
  final _formKey = GlobalKey<FormState>();
  final _expectedCtrl = TextEditingController();
  final _actualCtrl = TextEditingController();
  final _leadTimeCtrl = TextEditingController();
  final _packingCtrl = TextEditingController();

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
      showSheetSnack(context, 'Save or discard your calendar changes before refreshing.', error: true);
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
    _dateErrors = const {};
    _saveError = null;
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

  Map<String, String> _validateDates() {
    final errors = <String, String>{};

    void pair(String startKey, String endKey) {
      final start = _dates[startKey];
      final end = _dates[endKey];
      if (end != null && start == null) {
        errors[endKey] = 'Set the start date first.';
      } else if (start != null && end != null && end.isBefore(start)) {
        errors[endKey] = 'Must be on or after the start date.';
      }
    }

    pair(_landPrepStart, _landPrepEnd);
    pair(_plantingStart, _plantingEnd);
    pair(_harvestStart, _harvestEnd);

    final plantingStart = _dates[_plantingStart];
    final plantingEnd = _dates[_plantingEnd];
    final harvestStart = _dates[_harvestStart];
    final landPrepEnd = _dates[_landPrepEnd];
    final delivery = _dates[_deliveryDate];

    if (harvestStart != null && plantingStart != null && !harvestStart.isAfter(plantingStart)) {
      errors.putIfAbsent(_harvestStart, () => 'Harvest must start after planting starts.');
    } else if (harvestStart != null && plantingEnd != null && harvestStart.isBefore(plantingEnd)) {
      errors.putIfAbsent(_harvestStart, () => 'Harvest can\'t start before planting ends.');
    }
    if (landPrepEnd != null && plantingStart != null && landPrepEnd.isAfter(plantingStart)) {
      errors.putIfAbsent(_landPrepEnd, () => 'Land preparation should end before planting starts.');
    }
    if (delivery != null && harvestStart != null && delivery.isBefore(harvestStart)) {
      errors.putIfAbsent(_deliveryDate, () => 'Delivery can\'t be before the harvest starts.');
    }
    return errors;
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

  Future<void> _pickDate(String key) async {
    if (_saving) return;
    final now = DateTime.now();
    final first = DateTime(now.year - 10);
    final last = DateTime(now.year + 5, 12, 31);
    DateTime initial = _dates[key] ?? _anchorFor(key) ?? now;
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: _labelFor(key).toUpperCase(),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dates[key] = DateTime(picked.year, picked.month, picked.day);
      _dateErrors = const {};
      _saveError = null;
    });
  }

  /// A sensible month to open the picker on when the field is empty.
  DateTime? _anchorFor(String key) {
    switch (key) {
      case _landPrepEnd:
        return _dates[_landPrepStart];
      case _plantingStart:
        return _dates[_landPrepEnd];
      case _plantingEnd:
        return _dates[_plantingStart];
      case _harvestStart:
        return _dates[_plantingEnd] ?? _dates[_plantingStart];
      case _harvestEnd:
      case _deliveryDate:
        return _dates[_harvestStart];
    }
    return null;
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
    setState(() {
      _dates[key] = null;
      _dateErrors = const {};
      _saveError = null;
    });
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
          : 'Some dates need fixing. Check the fields marked in red'
              '${hiddenErrors ? ' (including "Land preparation & packing")' : ''}.';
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
      setState(() => _saveError = 'Some numbers can\'t be read. Use digits only, and whole days for '
          'lead time and packing duration (open "Land preparation & packing" if needed).');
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
        Center(child: Text('Loading crop calendar…', style: TextStyle(color: Colors.grey))),
      ];
    } else if (_server == null) {
      children = [
        const SizedBox(height: 24),
        SheetErrorState(message: _loadError ?? 'Couldn\'t load the crop calendar.', onRetry: _load),
      ];
    } else {
      children = _buildForm();
    }

    return RefreshIndicator(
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
    );
  }

  List<Widget> _buildForm() {
    final dirty = _isDirty;
    final server = _server!;

    return [
      if (_loading) const LinearProgressIndicator(color: kSheetGreen, minHeight: 2),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: kSheetGreenLight, borderRadius: BorderRadius.circular(12)),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 18, color: kSheetGreenDark),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Buyers see this crop as Upcoming before planting, Growing until harvest, '
                'and Ready from the harvest date, based on the dates below.',
                style: TextStyle(fontSize: 12, color: kSheetGreenDark),
              ),
            ),
          ],
        ),
      ),
      if (server.isEmpty) ...[
        const SizedBox(height: 10),
        Text(
          'No calendar dates have been set for this crop yet.',
          style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
        ),
      ],
      const SizedBox(height: 18),
      const SheetSectionTitle('Planting'),
      const SizedBox(height: 10),
      _datePair(_plantingStart, _plantingEnd),
      const SizedBox(height: 20),
      const SheetSectionTitle('Harvest'),
      const SizedBox(height: 10),
      _datePair(_harvestStart, _harvestEnd),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _numberField(
              controller: _expectedCtrl,
              label: 'Expected harvest',
              suffix: 'kg',
              decimal: true,
              validator: (v) => _validateDecimal(v, mustBePositive: true),
            ),
          ),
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
      ),
      const SizedBox(height: 20),
      const SheetSectionTitle('Pre-orders & delivery'),
      const SizedBox(height: 10),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _numberField(
              controller: _leadTimeCtrl,
              label: 'Pre-order lead time',
              suffix: 'days',
              decimal: false,
              validator: _validateDays,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: _dateTile(_deliveryDate, optional: true)),
        ],
      ),
      const SizedBox(height: 12),
      Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          initiallyExpanded: server.landPreparationStart != null ||
              server.landPreparationEnd != null ||
              server.packingDurationDays != null,
          title: const Text(
            'Land preparation & packing (optional)',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: kSheetGreenDark),
          ),
          children: [
            _datePair(_landPrepStart, _landPrepEnd),
            const SizedBox(height: 12),
            _numberField(
              controller: _packingCtrl,
              label: 'Packing duration',
              suffix: 'days',
              decimal: false,
              validator: _validateDays,
            ),
          ],
        ),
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
                  foregroundColor: Colors.grey.shade800,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Discard'),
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
                  : Text(dirty ? 'Save calendar' : 'No unsaved changes',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    ];
  }

  Widget _datePair(String startKey, String endKey) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _dateTile(startKey)),
        const SizedBox(width: 12),
        Expanded(child: _dateTile(endKey)),
      ],
    );
  }

  Widget _dateTile(String key, {bool optional = false}) {
    final value = _dates[key];
    final label = optional ? '${_labelFor(key)} (optional)' : _labelFor(key);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _saving ? null : () => _pickDate(key),
      child: InputDecorator(
        isEmpty: false,
        decoration: InputDecoration(
          labelText: label,
          errorText: _dateErrors[key],
          errorMaxLines: 3,
          isDense: true,
          contentPadding: const EdgeInsets.fromLTRB(12, 14, 4, 14),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          suffixIcon: value == null
              ? const Icon(Icons.calendar_month, color: kSheetGreen, size: 20)
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: _saving ? null : () => _clearDate(key),
                ),
        ),
        child: Text(
          value == null ? 'Not set' : formatSheetDate(value),
          style: TextStyle(
            fontSize: 14,
            color: value == null ? Colors.grey.shade500 : Colors.black87,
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
  }) {
    return TextFormField(
      controller: controller,
      enabled: !_saving,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      validator: validator,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      decoration: InputDecoration(
        labelText: label,
        hintText: 'Not set',
        suffixText: suffix,
        errorMaxLines: 2,
        isDense: true,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
