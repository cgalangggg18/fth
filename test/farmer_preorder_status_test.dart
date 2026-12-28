import 'package:farmm/services/listing_management_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a calendar with an expected harvest and both harvest dates takes pre-orders', () {
    final c = ListingCalendar(
      harvestingStart: DateTime(2027, 4, 1),
      harvestingEnd: DateTime(2027, 4, 8),
      expectedQuantityKg: 250,
    );
    expect(c.setsUpPreorders, isTrue);
    expect(c.preorderLimitKg, 200);
  });

  test('no expected harvest, or a missing harvest date: no pre-orders', () {
    expect(ListingCalendar(harvestingStart: DateTime(2027, 4, 1), harvestingEnd: DateTime(2027, 4, 8)).setsUpPreorders, isFalse);
    expect(ListingCalendar(harvestingStart: DateTime(2027, 4, 1), expectedQuantityKg: 250).setsUpPreorders, isFalse);
    expect(const ListingCalendar().preorderLimitKg, isNull);
  });
}
