import 'package:flutter/foundation.dart';
import '../models/crop_opex.dart';
import '../models/opex_item.dart';
import 'opex_service.dart';

/// Where the Crops tab gets crops and their OPEX from. Swap the
/// implementation to change the backend (or to run on local state) without
/// touching the controller or the UI.
abstract class CropOpexDataSource implements Listenable {
  List<OpexCrop> get crops;
  bool get isLoading;

  /// True once the crops were loaded successfully at least once.
  bool get hasLoaded;

  /// Why the last crops request failed, or null.
  String? get error;

  Future<void> refresh();
  Future<void> retryCrop(String cropId);
  Future<OpexWriteResult> addExpense(String cropId, OpexDraft draft);

  /// Saves the farmer's changes to the saved expense [before].
  Future<OpexWriteResult> updateExpense(String cropId, OpexExpense before, OpexDraft draft);
  Future<OpexWriteResult> deleteExpense(String cropId, String expenseId);
}

/// The real backend: the farmer's crop listings and their expenses, through
/// the shared [OpexService] cache, so the Expenses screen and the Crops tab
/// always show the same numbers.
class ServerCropOpexDataSource implements CropOpexDataSource {
  ServerCropOpexDataSource([OpexService? service]) : _service = service ?? OpexService.instance;

  final OpexService _service;

  @override
  void addListener(VoidCallback listener) => _service.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _service.removeListener(listener);

  @override
  List<OpexCrop> get crops => _service.entries.map(_toCrop).toList(growable: false);

  @override
  bool get isLoading => _service.isLoadingListings;

  @override
  bool get hasLoaded => _service.hasLoaded;

  @override
  String? get error => _service.listingsError;

  @override
  Future<void> refresh() => _service.refresh();

  @override
  Future<void> retryCrop(String cropId) => _service.retryListing(cropId);

  @override
  Future<OpexWriteResult> addExpense(String cropId, OpexDraft draft) async {
    final result = await _service.addExpense(cropId, tag: draft.tag, amount: draft.amount, date: draft.date);
    return OpexWriteResult(result.success, result.message);
  }

  /// `PATCH /api/farmers/listings/<id>/expenses/<expense_id>/`. The shared
  /// cache only changes when the server accepts the edit.
  @override
  Future<OpexWriteResult> updateExpense(String cropId, OpexExpense before, OpexDraft draft) async {
    final id = int.tryParse(before.id);
    if (id == null) return const OpexWriteResult(false, 'This expense can\'t be edited.');
    final result = await _service.updateExpense(
      cropId,
      id,
      tag: draft.tagFor(before),
      amount: draft.amount,
      date: draft.date,
    );
    return OpexWriteResult(result.success, result.message);
  }

  @override
  Future<OpexWriteResult> deleteExpense(String cropId, String expenseId) async {
    final id = int.tryParse(expenseId);
    if (id == null) return const OpexWriteResult(false, 'This expense can\'t be deleted.');
    final result = await _service.deleteExpense(cropId, id);
    return OpexWriteResult(result.success, result.message);
  }

  static OpexCrop _toCrop(OpexListingEntry e) {
    final listing = e.listing;
    return OpexCrop(
      id: e.listingId,
      name: e.displayName,
      emoji: listing.cropEmoji,
      stage: CropStageX.of(e.calendar),
      isVisibleToBuyers: listing.isActive,
      expenses: e.expenses?.map(OpexExpense.fromListingExpense).toList(growable: false),
      isLoading: e.isLoading || !e.initialLoadDone,
      error: e.expensesError,
      listing: listing,
      calendar: e.calendar,
    );
  }
}

/// Crops and expenses kept in memory only: for previews, tests, or a farmer
/// working offline before a backend sync exists.
class InMemoryCropOpexDataSource extends ChangeNotifier implements CropOpexDataSource {
  InMemoryCropOpexDataSource([List<OpexCrop> initial = const []]) : _crops = [...initial];

  final List<OpexCrop> _crops;
  int _nextId = 1;

  @override
  List<OpexCrop> get crops => List.unmodifiable(_crops);

  @override
  bool get isLoading => false;

  @override
  bool get hasLoaded => true;

  @override
  String? get error => null;

  @override
  Future<void> refresh() async => notifyListeners();

  @override
  Future<void> retryCrop(String cropId) async {}

  /// Adds a crop with no expenses yet and returns its id.
  String addCrop(String name, {String emoji = '🌱', CropStage stage = CropStage.notScheduled}) {
    final id = 'local-crop-${_nextId++}';
    _crops.add(OpexCrop(id: id, name: name.trim(), emoji: emoji, stage: stage, expenses: const []));
    notifyListeners();
    return id;
  }

  @override
  Future<OpexWriteResult> addExpense(String cropId, OpexDraft draft) async {
    final index = _crops.indexWhere((c) => c.id == cropId);
    if (index < 0) return const OpexWriteResult(false, 'That crop no longer exists.');
    final crop = _crops[index];
    final expense = OpexExpense(
      id: 'local-expense-${_nextId++}',
      category: draft.category,
      label: draft.category.label,
      amount: draft.amount,
      date: draft.date,
      note: draft.note?.trim().isEmpty ?? true ? null : draft.note!.trim(),
    );
    _crops[index] = crop.copyWith(expenses: [...?crop.expenses, expense]);
    notifyListeners();
    return const OpexWriteResult(true, 'Expense added.');
  }

  @override
  Future<OpexWriteResult> updateExpense(String cropId, OpexExpense before, OpexDraft draft) async {
    final index = _crops.indexWhere((c) => c.id == cropId);
    if (index < 0) return const OpexWriteResult(false, 'That crop no longer exists.');
    final crop = _crops[index];
    final expenses = crop.expenses ?? const <OpexExpense>[];
    if (!expenses.any((e) => e.id == before.id)) {
      return const OpexWriteResult(false, 'That expense no longer exists.');
    }
    // Same rule as the server: a kept tag keeps its label and note.
    final newTag = draft.tagFor(before);
    final parsed = newTag == null ? null : OpexTag.parse(newTag);
    final updated = OpexExpense(
      id: before.id,
      category: parsed?.category ?? before.category,
      label: parsed?.label ?? before.label,
      amount: draft.amount,
      date: draft.date ?? before.date,
      note: parsed == null ? before.note : parsed.note,
    );
    _crops[index] = crop.copyWith(expenses: [for (final e in expenses) e.id == before.id ? updated : e]);
    notifyListeners();
    return const OpexWriteResult(true, 'Expense updated.');
  }

  @override
  Future<OpexWriteResult> deleteExpense(String cropId, String expenseId) async {
    final index = _crops.indexWhere((c) => c.id == cropId);
    if (index < 0) return const OpexWriteResult(false, 'That crop no longer exists.');
    final crop = _crops[index];
    _crops[index] = crop.copyWith(expenses: [...?crop.expenses?.where((e) => e.id != expenseId)]);
    notifyListeners();
    return const OpexWriteResult(true, 'Expense deleted.');
  }
}
