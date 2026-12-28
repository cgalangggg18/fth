import 'package:farmm/utils/crop_growth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  int? days(String crop) => CropGrowth.forCrop(crop)?.typicalDays;

  test('crops are matched by their whole name', () {
    expect(days('Eggplant'), 68);
    expect(days('Tomatoes'), days('kamatis'));
    expect(days('Baby Corn'), isNot(days('Corn')));
    expect(days('Spring Onion'), isNot(days('Onion')));
    expect(days('Yam Bean'), 135);
    expect(days('Water spinach'), days('Kangkong'));
    expect(days('Lemongrass'), 105);
  });

  test('fruit trees and vines have no days from planting', () {
    for (final crop in ['Mango', 'Aratiles', 'Grapes', 'Young Coconut', 'Atis']) {
      expect(days(crop), isNull, reason: crop);
      expect(CropGrowth.isLongLived(crop), isTrue, reason: crop);
    }
    expect(CropGrowth.isLongLived('Kamatis'), isFalse);
    expect(CropGrowth.isLongLived('Pineapple'), isFalse);
  });

  test('tops, leaves and unknown crops are left to the farmer', () {
    for (final crop in ['Squash Tops', 'Chili Pepper Leaves', 'Banana Blossom', 'Something new']) {
      expect(days(crop), isNull, reason: crop);
      expect(CropGrowth.isLongLived(crop), isFalse, reason: crop);
    }
  });

  test('a crop can\'t be harvested on its planting day', () {
    final planted = DateTime(2026, 12, 27);
    expect(earliestHarvestDay('Tomato', planted), DateTime(2027, 1, 26)); // half of 60 days
    expect(earliestHarvestDay('Avocado', planted), DateTime(2026, 12, 27 + 180));
    expect(earliestHarvestDay('Some new crop', planted), DateTime(2026, 12, 28));
  });
}
