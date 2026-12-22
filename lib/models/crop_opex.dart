// Per-crop OPEX (operating expenses) models for the farmer Crops tab.
//
// A "crop" is one of the farmer's crop listings; its expenses live on the
// server at /api/farmers/listings/<id>/expenses/ as {tag, amount,
// expense_date}. The server has no note column, so a note is stored inside
// the tag after the category: "Fertilizer — 2 sacks urea" (see [OpexTag]).

import 'package:flutter/material.dart';
import '../services/listing_management_service.dart';
import 'farmer_listing_model.dart';

/// OPEX categories offered when logging an expense.
enum OpexCategory { seeds, fertilizer, pesticidesInputs, labor, irrigationFuel, transport, packaging, other }

extension OpexCategoryX on OpexCategory {
  String get label {
    switch (this) {
      case OpexCategory.seeds:
        return 'Seeds';
      case OpexCategory.fertilizer:
        return 'Fertilizer';
      case OpexCategory.pesticidesInputs:
        return 'Pesticides/Inputs';
      case OpexCategory.irrigationFuel:
        return 'Irrigation/Fuel';
      case OpexCategory.labor:
        return 'Labor';
      case OpexCategory.transport:
        return 'Transport';
      case OpexCategory.packaging:
        return 'Packaging';
      case OpexCategory.other:
        return 'Other';
    }
  }

  IconData get icon {
    switch (this) {
      case OpexCategory.seeds:
        return Icons.grass_rounded;
      case OpexCategory.fertilizer:
        return Icons.science_outlined;
      case OpexCategory.pesticidesInputs:
        return Icons.pest_control_outlined;
      case OpexCategory.irrigationFuel:
        return Icons.water_drop_outlined;
      case OpexCategory.labor:
        return Icons.groups_outlined;
      case OpexCategory.transport:
        return Icons.local_shipping_outlined;
      case OpexCategory.packaging:
        return Icons.inventory_2_outlined;
      case OpexCategory.other:
        return Icons.receipt_long_outlined;
    }
  }

  Color get color {
    switch (this) {
      case OpexCategory.seeds:
        return const Color(0xFF2E7D32);
      case OpexCategory.fertilizer:
        return const Color(0xFF6D4C41);
      case OpexCategory.pesticidesInputs:
        return const Color(0xFFC62828);
      case OpexCategory.irrigationFuel:
        return const Color(0xFF1565C0);
      case OpexCategory.labor:
        return const Color(0xFFEF6C00);
      case OpexCategory.transport:
        return const Color(0xFF5E35B1);
      case OpexCategory.packaging:
        return const Color(0xFF00838F);
      case OpexCategory.other:
        return const Color(0xFF546E7A);
    }
  }
}

/// The category and optional note packed into the server's single `tag`.
class OpexTag {
  /// Between the category and the note inside a tag.
  static const String separator = ' — ';

  /// The server's tag column length.
  static const int maxLength = 255;

  /// Longest note that always fits next to any category label.
  static const int maxNoteLength = 200;

  final OpexCategory category;

  /// The text before the note: the category label, or an older free-text
  /// tag (e.g. "Transport") kept as-is so nothing is renamed.
  final String label;
  final String? note;

  const OpexTag(this.category, this.label, this.note);

  static OpexTag parse(String tag) {
    final raw = tag.trim();
    final cut = raw.indexOf(separator);
    final head = (cut < 0 ? raw : raw.substring(0, cut)).trim();
    final noteText = cut < 0 ? '' : raw.substring(cut + separator.length).trim();
    final category = categoryOf(head);
    final label = head.isEmpty ? category.label : head;
    return OpexTag(category, label, noteText.isEmpty ? null : noteText);
  }

  /// "Fertilizer" or "Fertilizer — 2 sacks urea", cut to the server limit.
  static String encode(OpexCategory category, String? note) {
    final cleanNote = note?.trim().replaceAll(RegExp(r'\s+'), ' ') ?? '';
    final tag = cleanNote.isEmpty ? category.label : '${category.label}$separator$cleanNote';
    return tag.length <= maxLength ? tag : tag.substring(0, maxLength);
  }

  /// Maps a stored tag head to a category; older tags use loose matching.
  static OpexCategory categoryOf(String head) {
    final t = head.toLowerCase();
    for (final c in OpexCategory.values) {
      if (c.label.toLowerCase() == t) return c;
    }
    if (t.contains('seed')) return OpexCategory.seeds;
    if (t.contains('fertili')) return OpexCategory.fertilizer;
    if (t.contains('pesticide') || t.contains('herbicide') || t.contains('fungicide') || t.contains('input')) {
      return OpexCategory.pesticidesInputs;
    }
    if (t.contains('irrigat') || t.contains('fuel') || t.contains('water') || t.contains('diesel')) {
      return OpexCategory.irrigationFuel;
    }
    if (t.contains('labor') || t.contains('labour') || t.contains('wage')) return OpexCategory.labor;
    if (t.contains('transport') || t.contains('delivery') || t.contains('hauling')) return OpexCategory.transport;
    if (t.contains('packag') || t.contains('sack') || t.contains('crate')) return OpexCategory.packaging;
    return OpexCategory.other;
  }
}

/// One OPEX line of a crop.
class OpexExpense {
  final String id;
  final OpexCategory category;

  /// Shown name: the category label, or an older free-text tag.
  final String label;
  final double amount;
  final DateTime? date;
  final String? note;

  const OpexExpense({
    required this.id,
    required this.category,
    required this.label,
    required this.amount,
    this.date,
    this.note,
  });

  factory OpexExpense.fromListingExpense(ListingExpense e) {
    final tag = OpexTag.parse(e.tag);
    return OpexExpense(
      id: e.id.toString(),
      category: tag.category,
      label: tag.label,
      amount: e.amount,
      date: e.expenseDate,
      note: tag.note,
    );
  }

  /// The note shown when editing. An older free-text tag (e.g. "Transport
  /// fee to Manila") is put in front of the note so it isn't lost when the
  /// farmer saves a new category.
  String? get editNote {
    final oldText = label.toLowerCase() == category.label.toLowerCase() ? null : label;
    if (oldText == null) return note;
    return note == null ? oldText : '$oldText${OpexTag.separator}$note';
  }
}

/// A new expense the farmer is about to log, or the new values of an
/// expense being edited.
class OpexDraft {
  /// The server's amount column is DECIMAL(12, 2).
  static const double maxAmount = 9999999999.99;

  final OpexCategory category;
  final double amount;

  /// Null only when editing an older expense that never had a date.
  final DateTime? date;
  final String? note;

  const OpexDraft({required this.category, required this.amount, required this.date, this.note});

  String get tag => OpexTag.encode(category, note);

  /// A message for the farmer, or null when the draft can be saved.
  String? validate() {
    if (!amount.isFinite || amount <= 0) return 'Enter an amount greater than zero.';
    if (amount > maxAmount) return 'That amount is too large.';
    // Expenses record money already spent, so the date can't be after today.
    final d = date;
    if (d != null && _dateOnly(d).isAfter(_dateOnly(DateTime.now()))) {
      return 'The date can\'t be in the future.';
    }
    return null;
  }

  /// The tag to send when [before] is edited into this draft, or null to keep
  /// the saved tag (so an older free-text tag isn't renamed when only the
  /// amount or date changed).
  String? tagFor(OpexExpense before) {
    final sameNote = _clean(note) == _clean(before.editNote);
    return category == before.category && sameNote ? null : tag;
  }

  /// True when saving this draft over [before] would change nothing.
  bool sameAs(OpexExpense before) {
    final d = date;
    final b = before.date;
    final sameDate = d == null || b == null ? d == b : _dateOnly(d) == _dateOnly(b);
    return tagFor(before) == null && (amount - before.amount).abs() < 0.005 && sameDate;
  }

  static String _clean(String? text) => text?.trim().replaceAll(RegExp(r'\s+'), ' ') ?? '';
  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
}

/// Where a crop is in its season, from its crop calendar dates.
enum CropStage { notScheduled, upcoming, landPreparation, growing, harvesting, harvested }

extension CropStageX on CropStage {
  String get label {
    switch (this) {
      case CropStage.notScheduled:
        return 'Not scheduled';
      case CropStage.upcoming:
        return 'Upcoming';
      case CropStage.landPreparation:
        return 'Land preparation';
      case CropStage.growing:
        return 'Growing';
      case CropStage.harvesting:
        return 'Harvesting';
      case CropStage.harvested:
        return 'Harvested';
    }
  }

  Color get color {
    switch (this) {
      case CropStage.notScheduled:
        return const Color(0xFF616161);
      case CropStage.upcoming:
        return const Color(0xFF1E88E5);
      case CropStage.landPreparation:
        return const Color(0xFF8D6E63);
      case CropStage.growing:
        return const Color(0xFFF57C00);
      case CropStage.harvesting:
        return const Color(0xFF2E7D32);
      case CropStage.harvested:
        return const Color(0xFF00695C);
    }
  }

  IconData get icon {
    switch (this) {
      case CropStage.notScheduled:
        return Icons.event_busy;
      case CropStage.upcoming:
        return Icons.schedule;
      case CropStage.landPreparation:
        return Icons.agriculture;
      case CropStage.growing:
        return Icons.spa;
      case CropStage.harvesting:
        return Icons.content_cut;
      case CropStage.harvested:
        return Icons.check_circle;
    }
  }

  /// The stage from the calendar's own dates; null when no calendar is known.
  static CropStage? of(ListingCalendar? c, {DateTime? now}) {
    if (c == null) return null;
    final today = _dateOnly(now ?? DateTime.now());
    bool reached(DateTime? d) => d != null && !_dateOnly(d).isAfter(today);
    bool passed(DateTime? d) => d != null && _dateOnly(d).isBefore(today);

    if ((c.actualHarvestedKg ?? 0) > 0 || passed(c.harvestingEnd)) return CropStage.harvested;
    if (reached(c.harvestingStart)) return CropStage.harvesting;
    if (reached(c.plantingStart)) return CropStage.growing;
    if (reached(c.landPreparationStart)) return CropStage.landPreparation;
    final hasAnyDate = [
      c.landPreparationStart,
      c.landPreparationEnd,
      c.plantingStart,
      c.plantingEnd,
      c.harvestingStart,
      c.harvestingEnd,
    ].any((d) => d != null);
    return hasAnyDate ? CropStage.upcoming : CropStage.notScheduled;
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
}

/// One crop with its own OPEX lines and total.
class OpexCrop {
  final String id;
  final String name;
  final String emoji;

  /// Null while the crop calendar is unknown (not loaded or failed).
  final CropStage? stage;
  final bool isVisibleToBuyers;

  /// Null until the expenses were loaded at least once.
  final List<OpexExpense>? expenses;
  final bool isLoading;

  /// Why the expenses couldn't be loaded, or null.
  final String? error;

  /// The crop's listing and calendar, for its details; null when unknown.
  final FarmerListingModel? listing;
  final ListingCalendar? calendar;

  const OpexCrop({
    required this.id,
    required this.name,
    this.emoji = '🌱',
    this.stage,
    this.isVisibleToBuyers = true,
    this.expenses,
    this.isLoading = false,
    this.error,
    this.listing,
    this.calendar,
  });

  bool get expensesLoaded => expenses != null;
  int get expenseCount => expenses?.length ?? 0;

  /// Sum of this crop's expenses, or null while they aren't loaded.
  double? get totalOpex => expenses?.fold<double>(0, (sum, e) => sum + e.amount);

  /// Spend per category, largest first.
  List<MapEntry<OpexCategory, double>> get totalsByCategory {
    final totals = <OpexCategory, double>{};
    for (final e in expenses ?? const <OpexExpense>[]) {
      totals[e.category] = (totals[e.category] ?? 0) + e.amount;
    }
    return totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }

  /// Expenses newest first (undated last).
  List<OpexExpense> get expensesNewestFirst {
    final list = [...?expenses];
    list.sort((a, b) {
      if (a.date == null && b.date == null) return 0;
      if (a.date == null) return 1;
      if (b.date == null) return -1;
      return b.date!.compareTo(a.date!);
    });
    return list;
  }

  OpexCrop copyWith({List<OpexExpense>? expenses, bool? isLoading, String? error, bool clearError = false}) => OpexCrop(
        id: id,
        name: name,
        emoji: emoji,
        stage: stage,
        isVisibleToBuyers: isVisibleToBuyers,
        expenses: expenses ?? this.expenses,
        isLoading: isLoading ?? this.isLoading,
        error: clearError ? null : (error ?? this.error),
        listing: listing,
        calendar: calendar,
      );
}

/// Outcome of saving, editing or deleting an expense.
class OpexWriteResult {
  final bool success;
  final String message;

  const OpexWriteResult(this.success, this.message);
}
