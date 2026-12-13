import 'package:flutter/material.dart';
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

    if (stage.contains('ready') ||
        stage.contains('harvested') ||
        stage.contains('harvesting') ||
        stage.contains('packing') ||
        stage.trim() == 'harvest') {
      return CropStatus.ready;
    }
    if (crop.hasHarvestDate && !_dateOnly(crop.harvestDate).isAfter(today)) {
      return CropStatus.ready;
    }
    if (stage.contains('upcoming') ||
        stage.contains('planned') ||
        stage.contains('not planted') ||
        stage.contains('land prep')) {
      return CropStatus.upcoming;
    }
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

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
}
