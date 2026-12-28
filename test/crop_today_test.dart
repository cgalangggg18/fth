import 'package:farmm/models/crop_opex.dart';
import 'package:farmm/services/listing_management_service.dart';
import 'package:farmm/utils/crop_today.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final calendar = ListingCalendar(
    landPreparationStart: DateTime(2026, 12, 1),
    landPreparationEnd: DateTime(2026, 12, 5),
    plantingStart: DateTime(2026, 12, 10),
    plantingEnd: DateTime(2026, 12, 11),
    harvestingStart: DateTime(2027, 2, 16),
    harvestingEnd: DateTime(2027, 2, 20),
  );

  test('a growing crop shows its day, the days left and its progress', () {
    final t = CropToday.of(calendar, now: DateTime(2027, 1, 13));
    expect(t.stage, CropStage.growing);
    expect(t.headline!.values, {'day': 35, 'total': 68});
    expect(t.detail!.values, {'n': 34});
    expect(t.progress, closeTo(0.5, 0.001));
    expect(t.next, isNotNull);
    // A Growing photo is already there: nothing to ask for.
    expect(CropToday.of(calendar, now: DateTime(2027, 1, 13), photoStages: {'growing'}).next, isNull);
  });

  test('before planting, during harvest and after it', () {
    expect(CropToday.of(calendar, now: DateTime(2026, 12, 9)).headline!.text, 'Planting starts tomorrow');
    final harvesting = CropToday.of(calendar, now: DateTime(2027, 2, 20));
    expect(harvesting.stage, CropStage.harvesting);
    expect(harvesting.detail!.text, 'Last day of harvest');
    expect(CropToday.of(calendar, now: DateTime(2027, 3, 1)).stage, CropStage.harvested);
  });

  test('an empty calendar asks for the planting date', () {
    final t = CropToday.of(const ListingCalendar());
    expect(t.stage, CropStage.notScheduled);
    expect(t.progress, isNull);
    expect(t.next!.text, 'Set the planting date below.');
  });

  test('the work on a day includes both the first and the last day', () {
    expect(cropWorkOn(calendar, DateTime(2026, 12, 5)), [CropWork.landPreparation]);
    expect(cropWorkOn(calendar, DateTime(2026, 12, 6)), isEmpty);
    expect(cropWorkOn(calendar, DateTime(2026, 12, 11)), [CropWork.planting]);
    expect(cropWorkOn(calendar, DateTime(2027, 2, 16)), [CropWork.harvest]);
    // A start without an end counts as one day.
    final oneDay = ListingCalendar(plantingStart: DateTime(2026, 12, 10));
    expect(cropWorkOn(oneDay, DateTime(2026, 12, 10)), [CropWork.planting]);
    expect(cropWorkOn(oneDay, DateTime(2026, 12, 11)), isEmpty);
  });

  test('each job runs from its first until its last day', () {
    final spans = cropWorkSpans(calendar);
    expect(spans.map((s) => s.work), CropWork.values);
    expect(spans.last.start, DateTime(2027, 2, 16));
    expect(spans.last.end, DateTime(2027, 2, 20));
    expect(cropWorkSpans(const ListingCalendar()), isEmpty);
    expect(daysInSpan(DateTime(2027, 1, 15), DateTime(2027, 2, 14)), 31);
    expect(daysInSpan(DateTime(2027, 1, 15), DateTime(2027, 1, 15)), 1);
  });
}
