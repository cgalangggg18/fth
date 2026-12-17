import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/crop_service.dart';

/// Where a farmer's crop is in its calendar, from a buyer's point of view.
enum CropStatus {
  upcoming,
  growing,
  ready,

  /// The farmer entered no planting/harvest dates and no growth stage, so
  /// the app does not guess where the crop is in its season.
  unscheduled,
}

extension CropStatusX on CropStatus {
  String get label {
    switch (this) {
      case CropStatus.upcoming:
        return 'Upcoming';
      case CropStatus.growing:
        return 'Growing';
      case CropStatus.ready:
        return 'Ready for Harvest';
      case CropStatus.unscheduled:
        return 'Not scheduled';
    }
  }

  Color get color {
    switch (this) {
      case CropStatus.upcoming:
        return const Color(0xFF1E88E5); // blue
      case CropStatus.growing:
        return const Color(0xFFF57C00); // orange
      case CropStatus.ready:
        return const Color(0xFF2E7D32); // green
      case CropStatus.unscheduled:
        return const Color(0xFF616161); // grey
    }
  }

  Color get background => color.withValues(alpha: 0.12);

  IconData get icon {
    switch (this) {
      case CropStatus.upcoming:
        return Icons.schedule;
      case CropStatus.growing:
        return Icons.spa;
      case CropStatus.ready:
        return Icons.check_circle;
      case CropStatus.unscheduled:
        return Icons.event_busy;
    }
  }

  /// Ordering now reserves a harvest that has not happened yet.
  bool get isPreOrder => this == CropStatus.growing || this == CropStatus.upcoming;
}

class CropStatusResolver {
  /// Derives the status from the farmer's growth stage first, then the
  /// calendar dates:
  /// - Ready: stage says ready/harvest, or the expected harvest date has come.
  /// - Upcoming: planting date is still in the future.
  /// - Not scheduled: no dates and no growth stage at all (nothing to go on).
  /// - Growing: everything in between.
  static CropStatus of(CropData crop, {DateTime? now}) {
    final today = _dateOnly(now ?? DateTime.now());
    final stage = crop.growthStage.toLowerCase();

    if (isHarvestStage(stage)) return CropStatus.ready;
    if (crop.hasHarvestDate && !_dateOnly(crop.harvestDate).isAfter(today)) {
      return CropStatus.ready;
    }
    if (isBeforePlantingStage(stage)) return CropStatus.upcoming;
    if (crop.hasPlantingDate && _dateOnly(crop.plantingDate).isAfter(today)) {
      return CropStatus.upcoming;
    }
    if (!crop.hasHarvestDate && !crop.hasPlantingDate && stage.trim().isEmpty) {
      return CropStatus.unscheduled;
    }
    return CropStatus.growing;
  }

  /// Whole days until the expected harvest (negative if past). Null if unknown.
  static int? daysToHarvest(CropData crop, {DateTime? now}) {
    if (!crop.hasHarvestDate) return null;
    return _dateOnly(crop.harvestDate).difference(_dateOnly(now ?? DateTime.now())).inDays;
  }

  /// The growth stage says the crop is being harvested or already is
  /// ("Harvesting", "Packing", "Ready for delivery", "Harvested").
  static bool isHarvestStage(String growthStage) {
    final stage = _plainStage(growthStage);
    return stage.contains('ready') ||
        stage.contains('harvested') ||
        stage.contains('harvesting') ||
        stage.contains('packing') ||
        stage.contains('delivered') ||
        stage == 'harvest';
  }

  /// The growth stage says the crop is not planted yet ("Land preparation").
  static bool isBeforePlantingStage(String growthStage) {
    final stage = _plainStage(growthStage);
    return stage.contains('upcoming') ||
        stage.contains('planned') ||
        stage.contains('not planted') ||
        stage.contains('land prep');
  }

  /// The stage as buyers read it: "land_preparation" -> "Land preparation".
  /// Empty when the farmer set no stage.
  static String readableStage(String growthStage) {
    final stage = growthStage.trim().replaceAll('_', ' ');
    if (stage.isEmpty) return '';
    return stage[0].toUpperCase() + stage.substring(1);
  }

  /// Lower case, with "land_preparation" read as "land preparation".
  static String _plainStage(String growthStage) => growthStage.trim().toLowerCase().replaceAll('_', ' ');

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
}

/// What a buyer can do with a listing today: buy it now, or pre-order a
/// harvest that hasn't happened yet. Shown as a badge on the buyer screens.
/// Stock is not part of it: "Sold out" has its own badge.
enum SaleStatus {
  /// Harvested or being harvested, or the farmer simply listed stock with
  /// no growing info: the buyer can order it now.
  onSale,

  /// Still growing (or not planted yet): ordering reserves part of the
  /// coming harvest.
  preOrder,
}

class SaleStatusResolver {
  SaleStatusResolver._();

  static final DateFormat _shortDate = DateFormat('MMM d');
  static final DateFormat _longDate = DateFormat('MMM d, yyyy');

  /// Pre-order or On sale, using the same rules as [CropStatusResolver] so
  /// the two never disagree:
  /// - On sale: the stage says harvesting/packing/ready/harvested, or the
  ///   harvest start date is today or earlier, or there is no harvest date
  ///   and no growing info at all (the farmer listed stock to sell now).
  /// - Pre-order: everything else, i.e. the harvest date is still ahead, or
  ///   (no harvest date) the stage or planting date says it is still growing.
  /// A farmer's "Harvesting" update wins over a later planned harvest date,
  /// because the crop is being picked already.
  static SaleStatus of(CropData crop, {DateTime? now}) {
    return CropStatusResolver.of(crop, now: now).isPreOrder ? SaleStatus.preOrder : SaleStatus.onSale;
  }

  /// "On sale" or "Pre-order".
  static String label(SaleStatus s) => s == SaleStatus.onSale ? 'On sale' : 'Pre-order';

  /// The harvest date a pre-order waits for, or null when the crop is on
  /// sale or the farmer set no harvest date (never a made-up date).
  static DateTime? expectedHarvest(CropData crop, {DateTime? now}) {
    if (of(crop, now: now) != SaleStatus.preOrder || !crop.hasHarvestDate) return null;
    return crop.harvestDate;
  }

  /// Short label with the harvest date when known, e.g.
  /// "Pre-order · Harvest Jan 10". Same as [label] otherwise.
  static String labelWithDate(CropData crop, {DateTime? now}) {
    final status = of(crop, now: now);
    final harvest = expectedHarvest(crop, now: now);
    if (harvest == null) return label(status);
    return '${label(status)} · Harvest ${_shortDate.format(harvest)}';
  }

  /// One plain sentence for buyers about what the status means.
  static String explanation(CropData crop, {DateTime? now}) {
    if (of(crop, now: now) == SaleStatus.onSale) {
      // On sale with no harvest stage or date: the farmer just listed stock.
      return CropStatusResolver.isHarvestStage(crop.growthStage) || crop.hasHarvestDate
          ? 'Harvest has started. You can order it now.'
          : 'Available now. The farmer listed this stock for sale.';
    }
    final harvest = expectedHarvest(crop, now: now);
    if (harvest != null) {
      return 'Still growing. Expected harvest ${_longDate.format(harvest)}. '
          'Order now to reserve part of the harvest.';
    }
    return 'Still growing. Order now to reserve part of the harvest.';
  }
}
