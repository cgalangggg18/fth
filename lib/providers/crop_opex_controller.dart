import 'package:flutter/foundation.dart';
import '../models/crop_opex.dart';
import '../services/crop_opex_data_source.dart';

/// State for the Crops tab: every crop with its own OPEX list and total,
/// plus which crops are saving. All data access goes through [source].
class CropOpexController extends ChangeNotifier {
  CropOpexController({CropOpexDataSource? source}) : source = source ?? ServerCropOpexDataSource() {
    this.source.addListener(_onSourceChanged);
    _crops = this.source.crops;
  }

  final CropOpexDataSource source;

  List<OpexCrop> _crops = const [];
  final Set<String> _savingCropIds = {};
  bool _disposed = false;

  List<OpexCrop> get crops => _crops;
  bool get isLoading => source.isLoading;
  bool get hasLoaded => source.hasLoaded;
  String? get error => source.error;

  OpexCrop? cropById(String id) {
    for (final c in _crops) {
      if (c.id == id) return c;
    }
    return null;
  }

  bool isSaving(String cropId) => _savingCropIds.contains(cropId);

  /// OPEX over every crop whose expenses are loaded.
  double get totalOpex => _crops.fold<double>(0, (sum, c) => sum + (c.totalOpex ?? 0));
  int get totalExpenseCount => _crops.fold<int>(0, (sum, c) => sum + c.expenseCount);

  /// False while some crops' expenses are missing from [totalOpex].
  bool get totalIsComplete => _crops.every((c) => c.expensesLoaded);

  /// Loads the crops the first time they are needed.
  Future<void> ensureLoaded() async {
    if (source.hasLoaded || source.isLoading) return;
    await source.refresh();
  }

  Future<void> refresh() => source.refresh();
  Future<void> retryCrop(String cropId) => source.retryCrop(cropId);

  Future<OpexWriteResult> addExpense(String cropId, OpexDraft draft) async {
    final problem = draft.validate();
    if (problem != null) return OpexWriteResult(false, problem);
    if (cropById(cropId) == null) return const OpexWriteResult(false, 'That crop is no longer in your list.');
    return _guard(cropId, () => source.addExpense(cropId, draft));
  }

  /// Saves an edit of [before]. The crop's total and the overall total
  /// update as soon as the source reports the saved expense.
  Future<OpexWriteResult> updateExpense(String cropId, OpexExpense before, OpexDraft draft) async {
    final problem = draft.validate();
    if (problem != null) return OpexWriteResult(false, problem);
    if (cropById(cropId) == null) return const OpexWriteResult(false, 'That crop is no longer in your list.');
    return _guard(cropId, () => source.updateExpense(cropId, before, draft));
  }

  Future<OpexWriteResult> deleteExpense(String cropId, String expenseId) =>
      _guard(cropId, () => source.deleteExpense(cropId, expenseId));

  Future<OpexWriteResult> _guard(String cropId, Future<OpexWriteResult> Function() write) async {
    if (!_savingCropIds.add(cropId)) {
      return const OpexWriteResult(false, 'Still saving the last change for this crop.');
    }
    _notify();
    try {
      return await write();
    } catch (e) {
      debugPrint('CropOpexController write failed: $e');
      return const OpexWriteResult(false, 'Something went wrong. Please try again.');
    } finally {
      _savingCropIds.remove(cropId);
      _notify();
    }
  }

  void _onSourceChanged() {
    _crops = source.crops;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    source.removeListener(_onSourceChanged);
    super.dispose();
  }
}
