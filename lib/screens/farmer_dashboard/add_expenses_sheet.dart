import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/services.dart';
import '../../models/crop_opex.dart';
import '../../services/api_errors.dart';
import '../../services/opex_service.dart';
import '../../utils/number_input.dart';
import '../../widgets/crop_opex_widgets.dart';
import 'form_back_guard.dart';
import '../../localization/app_phrases.dart';
import '../../utils/capitalize_input.dart';

/// Expense amounts: digits and one dot, at most 2 decimals, and at most 10
/// digits before the dot (the server's DECIMAL(12, 2) amount column).
final TextInputFormatter _amountFormatter = DecimalInput.formatter(decimals: 2, maxIntegerDigits: 10);

const _sheetShape = RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24)));

/// A crop the farmer can log expenses for.
class ExpenseCropOption {
  final String id;
  final String name;
  final String emoji;

  const ExpenseCropOption({required this.id, required this.name, this.emoji = '🌱'});
}

/// Saves one expense line; returns the server's answer.
typedef SaveExpense = Future<OpexWriteResult> Function(String cropId, OpexDraft draft);

/// Saves through [OpexService] so every expense screen sees the new lines.
Future<OpexWriteResult> saveExpenseViaOpexService(String cropId, OpexDraft draft) async {
  final r = await OpexService.instance.addExpense(cropId, tag: draft.tag, amount: draft.amount, date: draft.date);
  return OpexWriteResult(r.success, r.message);
}

/// Opens the "Add expenses" form: every category of one crop on one page,
/// saved together. With [cropId] the crop is fixed; otherwise the farmer picks
/// it from [crops] (re-read whenever [cropsListenable] changes).
///
/// [onSaved] runs once after a save round that stored at least one line, even
/// if the farmer closes the form afterwards (e.g. to retry the failed lines).
Future<void> showAddExpensesSheet(
  BuildContext context, {
  required List<ExpenseCropOption> Function() crops,
  Listenable? cropsListenable,
  bool Function()? cropsLoading,
  String? cropId,
  SaveExpense save = saveExpenseViaOpexService,
  void Function(int savedCount, double savedTotal)? onSaved,
}) {
  Widget sheet() => AddExpensesSheet(
        crops: crops(),
        cropsLoading: cropsLoading?.call() ?? false,
        cropId: cropId,
        save: save,
        onSaved: onSaved,
      );

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // Back or a tap outside closes it (asking first if amounts were typed);
    // a swipe would drop them silently.
    enableDrag: false,
    shape: _sheetShape,
    builder: (_) => cropsListenable == null
        ? sheet()
        : AnimatedBuilder(animation: cropsListenable, builder: (_, _) => sheet()),
  );
}

class AddExpensesSheet extends StatefulWidget {
  const AddExpensesSheet({
    super.key,
    required this.crops,
    this.cropsLoading = false,
    this.cropId,
    this.save = saveExpenseViaOpexService,
    this.onSaved,
  });

  final List<ExpenseCropOption> crops;
  final bool cropsLoading;

  /// Fixed crop, or null to show a crop picker.
  final String? cropId;
  final SaveExpense save;
  final void Function(int savedCount, double savedTotal)? onSaved;

  @override
  State<AddExpensesSheet> createState() => _AddExpensesSheetState();
}

/// One amount row of the form.
class _Line {
  _Line(this.category, {this.extra = false}) : showNote = category == OpexCategory.other;

  final OpexCategory category;

  /// An added "Other" row that the farmer can remove again.
  final bool extra;
  final TextEditingController amount = TextEditingController();
  final TextEditingController note = TextEditingController();
  bool showNote;
  String? error;

  double? get value => DecimalInput.parse(amount.text);
  bool get isFilled => amount.text.trim().isNotEmpty;

  void dispose() {
    amount.dispose();
    note.dispose();
  }
}

class _AddExpensesSheetState extends State<AddExpensesSheet> {
  late final List<_Line> _lines = [for (final c in OpexCategory.values) _Line(c)];
  DateTime _date = DateTime.now();
  String? _cropId;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _cropId = widget.cropId ?? (widget.crops.length == 1 ? widget.crops.first.id : null);
  }

  @override
  void dispose() {
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  List<_Line> get _filled => _lines.where((l) => l.isFilled).toList();

  /// Amounts or notes typed but not saved yet.
  bool get _hasChanges => _lines.any((l) => l.isFilled || l.note.text.trim().isNotEmpty);
  double get _total => _filled.fold<double>(0, (sum, l) => sum + (l.value ?? 0));

  ExpenseCropOption? get _crop {
    for (final c in widget.crops) {
      if (c.id == _cropId) return c;
    }
    return null;
  }

  void _addOtherLine() => setState(() => _lines.add(_Line(OpexCategory.other, extra: true)));

  void _removeLine(_Line line) {
    setState(() => _lines.remove(line));
    line.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await _pickExpenseDate(context, _date, helpText: context.tr('DATE OF THESE EXPENSES'));
    if (picked != null && mounted) setState(() => _date = picked);
  }

  /// Checks every filled row; returns the drafts or null when one is wrong.
  List<(_Line, OpexDraft)>? _validate() {
    final drafts = <(_Line, OpexDraft)>[];
    var ok = true;
    for (final line in _lines) {
      line.error = null;
      if (!line.isFilled) continue;
      final value = line.value;
      if (value == null) {
        line.error = 'Enter a number';
        ok = false;
        continue;
      }
      final draft = OpexDraft(
        category: line.category,
        amount: value,
        date: _date,
        note: line.note.text.trim().isEmpty ? null : line.note.text.trim(),
      );
      final problem = draft.validate();
      if (problem != null) {
        line.error = problem;
        ok = false;
        continue;
      }
      drafts.add((line, draft));
    }
    return ok ? drafts : null;
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    final cropId = _crop?.id;
    if (cropId == null) {
      setState(() => _error = 'Choose which crop these expenses are for.');
      return;
    }
    final drafts = _validate();
    if (drafts == null) {
      setState(() => _error = 'Fix the amounts marked in red.');
      return;
    }
    if (drafts.isEmpty) {
      setState(() => _error = 'Enter at least one amount.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    // The server takes one expense per request. Saved rows are cleared right
    // away so tapping Save again only retries the ones that failed.
    var savedCount = 0;
    var savedTotal = 0.0;
    var failed = 0;
    var unsure = 0;
    for (final (line, draft) in drafts) {
      OpexWriteResult result;
      try {
        result = await widget.save(cropId, draft);
      } catch (e) {
        result = const OpexWriteResult(false, 'Couldn\'t save. Check your internet connection.');
      }
      if (result.success) {
        savedCount++;
        savedTotal += draft.amount;
        if (line.extra) {
          _lines.remove(line);
          line.dispose();
        } else {
          line.amount.clear();
          line.note.clear();
          line.showNote = line.category == OpexCategory.other;
        }
      } else {
        failed++;
        // The server was too slow to say whether this row was saved.
        if (result.message == ApiErrors.maybeNotSaved) unsure++;
        line.error = result.message;
      }
      if (mounted) setState(() {});
    }

    if (savedCount > 0) widget.onSaved?.call(savedCount, savedTotal);
    if (!mounted) return;
    if (failed == 0) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _saving = false;
      if (unsure > 0) {
        // Saving again blindly could record the same expense twice.
        _error = 'The server was slow, so the rows still filled in may or may not have been saved. '
            'Check the crop\'s expense list before saving them again.';
      } else {
        _error = savedCount == 0
            ? 'Nothing was saved. Check the rows marked in red and try again.'
            : 'Saved $savedCount of ${drafts.length}. The rows still filled in were not saved; tap Save to try them again.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final filled = _filled.length;
    final total = _total;

    return FormBackGuard(
      isSheet: true,
      saving: _saving,
      hasChanges: () => _hasChanges,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _SheetHandle(),
                    const TrText(
                      'ADD EXPENSES',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: FarmerThemeColors.dark),
                    ),
                    const SizedBox(height: 4),
                    TrText(
                      'Fill in what you spent on each. Leave the rest empty.',
                      style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700)),
                    ),
                    const SizedBox(height: 14),
                    _cropRow(),
                    const SizedBox(height: 12),
                    _dateRow(),
                    const SizedBox(height: 8),
                    for (final line in _lines) _lineRow(line),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _saving ? null : _addOtherLine,
                        icon: const Icon(Icons.add, size: 18),
                        label: const TrText('Add another expense'),
                        style: TextButton.styleFrom(foregroundColor: FarmerThemeColors.dark),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 4),
                      TrText(_error!, style: TextStyle(color: AppColors.ink(Colors.red.shade700), fontWeight: FontWeight.w600, fontSize: 13)),
                    ],
                  ],
                ),
              ),
            ),
            // Total and Save stay visible while scrolling the rows.
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: Colors.grey.shade200)),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TrText(
                            filled == 1 ? 'Total · 1 expense' : 'Total · {count} expenses',
                            values: {'count': filled},
                            style: TextStyle(color: AppColors.ink(Colors.grey.shade700)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TrText(
                          opexPeso.format(total),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: FarmerThemeColors.dark),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ElevatedButton(
                      onPressed: _saving || filled == 0 ? null : _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: FarmerThemeColors.primary,
                        disabledBackgroundColor: FarmerThemeColors.primary.withValues(alpha: 0.45),
                        minimumSize: const Size(double.infinity, 50),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: _saving
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : TrText(
                              filled <= 1 ? 'Save expense' : 'Save {count} expenses',
                              values: {'count': filled},
                              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cropRow() {
    final fixed = widget.cropId != null ? _crop : null;
    if (widget.cropId != null) {
      return TrText(
        fixed == null || fixed.name.trim().isEmpty ? 'For this crop' : 'For {crop}',
        values: {'crop': fixed == null ? '' : '${fixed.emoji} ${fixed.name}'},
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      );
    }
    final crops = widget.crops;
    if (crops.isEmpty) {
      return widget.cropsLoading
          ? const Row(children: [
              SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 10),
              TrText('Loading your crops…'),
            ])
          : TrText('You have no crops yet. Add a crop first, then log its expenses.',
              style: TextStyle(color: AppColors.ink(Colors.grey.shade700)));
    }
    final selected = crops.any((c) => c.id == _cropId) ? _cropId : null;
    return DropdownButtonFormField<String>(
      // Rebuilt when the selection is reset because the crop disappeared.
      key: ValueKey(selected),
      initialValue: selected,
      isExpanded: true,
      decoration: _inputBox(label: context.tr('Crop'), hint: context.tr('Choose a crop')),
      items: [
        for (final c in crops) DropdownMenuItem(value: c.id, child: Text(context.cropName('${c.emoji}  ${c.name}'), overflow: TextOverflow.ellipsis)),
      ],
      onChanged: _saving ? null : (id) => setState(() => _cropId = id),
    );
  }

  Widget _dateRow() => _DateField(date: _date, onTap: _saving ? null : _pickDate);

  Widget _lineRow(_Line line) {
    final c = line.category;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: c.color.withValues(alpha: 0.12),
                child: Icon(c.icon, size: 17, color: c.color),
              ),
              const SizedBox(width: 10),
              Expanded(
                // The whole label is the "+ note" button (at least 48 px
                // tall), not just the small grey words.
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _saving || line.showNote ? null : () => setState(() => line.showNote = true),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TrText(c.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (!line.showNote)
                          TrText(
                            '+ note',
                            semanticsLabel: 'Add a note',
                            style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 130,
                child: TextField(
                  controller: line.amount,
                  enabled: !_saving,
                  textAlign: TextAlign.right,
                  keyboardType: DecimalInput.keyboard,
                  inputFormatters: [_amountFormatter],
                  onChanged: (_) => setState(() {
                    line.error = null;
                    _error = null;
                  }),
                  decoration: _inputBox(hint: '0.00', prefix: '₱ ', error: line.error != null),
                ),
              ),
              if (line.extra)
                IconButton(
                  tooltip: context.tr('Remove'),
                  icon: Icon(Icons.close, size: 18, color: AppColors.ink(Colors.grey.shade600)),
                  onPressed: _saving ? null : () => _removeLine(line),
                ),
            ],
          ),
          if (line.showNote)
            Padding(
              padding: const EdgeInsets.only(left: 42, top: 6),
              child: TextField(
                inputFormatters: [CapitalizeInput.sentences],
                controller: line.note,
                enabled: !_saving,
                maxLength: OpexTag.maxNoteLength,
                textCapitalization: TextCapitalization.sentences,
                decoration: _inputBox(
                  hint: c == OpexCategory.other ? 'What was it for? e.g. Hired tractor' : 'Note (optional)',
                ).copyWith(counterText: ''),
              ),
            ),
          if (line.error != null)
            Padding(
              padding: const EdgeInsets.only(left: 42, top: 4),
              child: TrText(line.error!, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.red.shade700))),
            ),
        ],
      ),
    );
  }

}

// --- Edit one expense ---------------------------------------------------------

/// Saves the farmer's changes to one expense; returns the server's answer.
typedef SaveExpenseEdit = Future<OpexWriteResult> Function(OpexDraft draft);

/// Opens the "Edit expense" form for one saved expense (category, amount,
/// date and note). Used by the Crops tab and the Expenses screen.
///
/// Completes with true when the server accepted the change. When the save
/// fails the form stays open with the farmer's input and the server's
/// message, and the saved expense is left as it was.
Future<bool> showEditExpenseSheet(
  BuildContext context, {
  required OpexExpense expense,
  required SaveExpenseEdit save,
  String? cropName,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // The form must stay open until the server answers.
    enableDrag: false,
    shape: _sheetShape,
    builder: (_) => EditExpenseSheet(expense: expense, save: save, cropName: cropName),
  );
  return saved == true;
}

class EditExpenseSheet extends StatefulWidget {
  const EditExpenseSheet({super.key, required this.expense, required this.save, this.cropName});

  /// The saved expense being edited.
  final OpexExpense expense;
  final SaveExpenseEdit save;

  /// Shown under the title, e.g. "🌽 Corn · Batch #3".
  final String? cropName;

  @override
  State<EditExpenseSheet> createState() => _EditExpenseSheetState();
}

class _EditExpenseSheetState extends State<EditExpenseSheet> {
  late OpexCategory _category = widget.expense.category;
  late final TextEditingController _amount = TextEditingController(text: widget.expense.amount.toStringAsFixed(2));
  late final TextEditingController _note = TextEditingController(text: widget.expense.editNote ?? '');

  /// Stays null for an older expense that never had a date, until the
  /// farmer picks one (the date can be changed but not removed).
  late DateTime? _date = widget.expense.date;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _clearError() {
    if (_error != null) setState(() => _error = null);
  }

  /// The form differs from the saved expense.
  bool get _hasChanges {
    final e = widget.expense;
    return _category != e.category ||
        _amount.text.trim() != e.amount.toStringAsFixed(2) ||
        _note.text.trim() != (e.editNote ?? '').trim() ||
        _date != e.date;
  }

  Future<void> _pickDate() async {
    final picked = await _pickExpenseDate(context, _date);
    if (picked != null && mounted) {
      setState(() {
        _date = picked;
        _error = null;
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();

    final amount = DecimalInput.parse(_amount.text);
    if (amount == null) {
      setState(() => _error = 'Enter the amount in pesos, e.g. 1500.');
      return;
    }
    final note = _note.text.trim();
    final draft = OpexDraft(category: _category, amount: amount, date: _date, note: note.isEmpty ? null : note);
    final problem = draft.validate();
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    // Nothing changed: just close.
    if (draft.sameAs(widget.expense)) {
      Navigator.pop(context, false);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    OpexWriteResult result;
    try {
      result = await widget.save(draft);
    } catch (e) {
      result = const OpexWriteResult(false, 'Couldn\'t save. Check your internet connection.');
    }
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, true);
      return;
    }
    // Keep what the farmer typed and show the server's message.
    setState(() {
      _saving = false;
      _error = result.message.isNotEmpty ? result.message : 'Couldn\'t save the expense. Please try again.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final cropName = widget.cropName?.trim() ?? '';

    return FormBackGuard(
      isSheet: true,
      saving: _saving,
      hasChanges: () => _hasChanges,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SheetHandle(),
                const TrText(
                  'EDIT EXPENSE',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: FarmerThemeColors.dark),
                ),
                if (cropName.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  TrText('For {crop}', values: {'crop': cropName}, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700))),
                ],
                const SizedBox(height: 14),
                const TrText('Category', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [for (final c in OpexCategory.values) _categoryChip(c)],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _amount,
                  enabled: !_saving,
                  keyboardType: DecimalInput.keyboard,
                  inputFormatters: [_amountFormatter],
                  onChanged: (_) => _clearError(),
                  decoration: _inputBox(label: context.tr('Amount'), hint: '0.00', prefix: '₱ '),
                ),
                const SizedBox(height: 12),
                _DateField(date: _date, onTap: _saving ? null : _pickDate),
                const SizedBox(height: 12),
                TextField(
                  inputFormatters: [CapitalizeInput.sentences],
                  controller: _note,
                  enabled: !_saving,
                  maxLength: OpexTag.maxNoteLength,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => _clearError(),
                  decoration: _inputBox(label: context.tr('Note (optional)'), hint: context.tr('e.g. 2 sacks urea')).copyWith(counterText: ''),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  TrText(_error!, style: TextStyle(color: AppColors.ink(Colors.red.shade700), fontWeight: FontWeight.w600, fontSize: 13)),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving ? null : () => Navigator.pop(context, false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: FarmerThemeColors.dark,
                          minimumSize: const Size(0, 50),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const TrText('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: _saving ? null : _save,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: FarmerThemeColors.primary,
                          disabledBackgroundColor: FarmerThemeColors.primary.withValues(alpha: 0.45),
                          minimumSize: const Size(0, 50),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: _saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : const TrText(
                                'Save changes',
                                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _categoryChip(OpexCategory c) {
    final selected = _category == c;
    return ChoiceChip(
      avatar: Icon(c.icon, size: 16, color: c.color),
      label: TrText(c.label),
      selected: selected,
      showCheckmark: false,
      selectedColor: FarmerThemeColors.lightBg,
      side: BorderSide(color: selected ? FarmerThemeColors.primary : Colors.grey.shade300),
      labelStyle: TextStyle(
        fontSize: 12,
        color: selected ? FarmerThemeColors.dark : AppColors.text,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
      ),
      onSelected: _saving
          ? null
          : (_) => setState(() {
                _category = c;
                _error = null;
              }),
    );
  }
}

// --- Shared pieces of the two forms -------------------------------------------

/// Date picker for expenses. Future dates can't be picked, because an expense
/// is money already spent; an older future date starts at today.
Future<DateTime?> _pickExpenseDate(BuildContext context, DateTime? current, {String helpText = 'EXPENSE DATE'}) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  var first = DateTime(now.year - 5);
  var initial = current == null ? today : DateTime(current.year, current.month, current.day);
  if (initial.isAfter(today)) initial = today;
  if (initial.isBefore(first)) first = initial;
  return showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: first,
    lastDate: today,
    helpText: context.tr(helpText),
    builder: (ctx, child) => Theme(
      data: Theme.of(ctx).copyWith(colorScheme: Theme.of(ctx).colorScheme.copyWith(primary: FarmerThemeColors.primary)),
      child: child!,
    ),
  );
}

/// The tappable "Date" box of both forms.
class _DateField extends StatelessWidget {
  const _DateField({required this.date, required this.onTap});

  final DateTime? date;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          decoration: _inputBox(
            label: context.tr('Date'),
            suffix: const Icon(Icons.calendar_month_outlined, color: FarmerThemeColors.primary),
          ),
          child: TrText(
            date == null ? 'No date · tap to add' : opexDate.format(date!),
            style: date == null ? TextStyle(color: AppColors.ink(Colors.grey.shade600)) : null,
          ),
        ),
      );
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 40,
          height: 4,
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
        ),
      );
}

InputDecoration _inputBox({String? label, String? hint, String? prefix, Widget? suffix, bool error = false}) {
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: color, width: width));
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixText: prefix,
    suffixIcon: suffix,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: border(Colors.grey.shade300),
    enabledBorder: border(error ? Colors.red.shade400 : Colors.grey.shade300),
    focusedBorder: border(error ? Colors.red.shade400 : FarmerThemeColors.primary, 1.5),
  );
}
