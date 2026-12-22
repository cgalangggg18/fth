import '../models/crop_opex.dart' show CropStage, CropStageX;
import '../services/listing_management_service.dart' show ListingCalendar;
import 'crop_growth.dart' show dayOf;

/// A sentence with its {placeholder} values, for TrText.
typedef Phrase = ({String text, Map<String, Object?> values});

Phrase _p(String text, [Map<String, Object?> values = const {}]) => (text: text, values: values);

/// Whole days from [from] to [to] (daylight-saving safe).
int daysApart(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// Where a crop is today, worked out only from its calendar's own dates:
/// its stage, a line such as "Day 25 of 68", what comes next, and how far
/// along it is from planting to harvest.
class CropToday {
  final CropStage stage;
  final Phrase? headline;
  final Phrase? detail;

  /// What the farmer can do now, or null.
  final Phrase? next;

  /// 0 to 1 from planting to the first harvest day; null when unknown.
  final double? progress;

  const CropToday({required this.stage, this.headline, this.detail, this.next, this.progress});

  static Phrase _inDays(String one, String many, String today, int days) =>
      days <= 0 ? _p(today) : (days == 1 ? _p(one) : _p(many, {'n': days}));

  /// [photoStages]: the stages that already have a growth photo.
  static CropToday of(ListingCalendar c, {Set<String> photoStages = const {}, DateTime? now}) {
    final today = dayOf(now ?? DateTime.now());
    final stage = CropStageX.of(c, now: today) ?? CropStage.notScheduled;
    final planting = c.plantingStart;
    final harvest = c.harvestingStart;

    Phrase? untilPlanting() => planting == null || !dayOf(planting).isAfter(today)
        ? null
        : _inDays('Planting starts tomorrow', 'Planting in {n} days', 'Planting starts today', daysApart(today, planting));
    Phrase? untilHarvest() => harvest == null || !dayOf(harvest).isAfter(today)
        ? null
        : _inDays('Harvest starts tomorrow', '{n} days until harvest', 'Harvest starts today', daysApart(today, harvest));

    switch (stage) {
      case CropStage.notScheduled:
        return CropToday(
          stage: stage,
          headline: _p('No dates yet'),
          next: _p('Set the planting date below.'),
        );
      case CropStage.upcoming:
        final land = c.landPreparationStart;
        final landAhead = land != null && dayOf(land).isAfter(today);
        return CropToday(
          stage: stage,
          headline: landAhead
              ? _inDays('Land preparation starts tomorrow', 'Land preparation in {n} days',
                  'Land preparation starts today', daysApart(today, land))
              : (untilPlanting() ?? untilHarvest()),
          detail: landAhead ? untilPlanting() : (untilPlanting() == null ? null : untilHarvest()),
        );
      case CropStage.landPreparation:
        return CropToday(
          stage: stage,
          headline: untilPlanting() ?? _p('Preparing the land'),
          detail: untilHarvest(),
          next: planting == null ? _p('Set the planting date below.') : null,
        );
      case CropStage.growing:
        final day = daysApart(planting!, today) + 1;
        final total = harvest == null ? null : daysApart(planting, harvest);
        final known = total != null && total > 0;
        return CropToday(
          stage: stage,
          headline: known ? _p('Day {day} of {total}', {'day': day, 'total': total}) : _p('Day {day} since planting', {'day': day}),
          detail: untilHarvest(),
          progress: known ? (daysApart(planting, today) / total).clamp(0.0, 1.0) : null,
          next: harvest == null
              ? _p('Set the days to harvest below.')
              : (photoStages.contains('growing') ? null : _p('Add a Growing photo so buyers can see your crop.')),
        );
      case CropStage.harvesting:
        final end = c.harvestingEnd;
        return CropToday(
          stage: stage,
          headline: _p('Harvest time'),
          detail: end == null
              ? null
              : _inDays('Harvest ends tomorrow', '{n} days left to harvest', 'Last day of harvest', daysApart(today, end)),
          progress: planting == null ? null : 1,
          next: _p('Enter the kg you harvested, then update your stock.'),
        );
      case CropStage.harvested:
        return CropToday(
          stage: stage,
          headline: _p('Harvest finished'),
          progress: planting == null ? null : 1,
          next: c.actualHarvestedKg == null ? _p('Enter the kg you harvested.') : null,
        );
    }
  }
}

/// The kinds of work shown on the calendar of all crops.
enum CropWork { landPreparation, planting, harvest }

/// The work planned in [c] on [day], from its start to its end date. A start
/// without an end counts as one day.
List<CropWork> cropWorkOn(ListingCalendar c, DateTime day) {
  final d = dayOf(day);
  bool within(DateTime? start, DateTime? end) {
    if (start == null) return false;
    final last = end == null || end.isBefore(start) ? start : end;
    return !d.isBefore(dayOf(start)) && !d.isAfter(dayOf(last));
  }

  return [
    if (within(c.landPreparationStart, c.landPreparationEnd)) CropWork.landPreparation,
    if (within(c.plantingStart, c.plantingEnd)) CropWork.planting,
    if (within(c.harvestingStart, c.harvestingEnd)) CropWork.harvest,
  ];
}
