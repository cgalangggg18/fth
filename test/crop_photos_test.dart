import 'dart:io';

import 'package:farmm/utils/crop_photos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a crop finds its ready-made photo', () {
    expect(cropPhotoFor(['Eggplant'])?.file, 'eggplant');
    expect(cropPhotoFor(['Eggplant (Long purple)'])?.file, 'eggplant');
    // By its Filipino name, and by the end of a longer name.
    expect(cropPhotoFor(['Talong'])?.file, 'eggplant');
    expect(cropPhotoFor(['Carabao mango'])?.file, 'mango');
    // The crop type comes before the farmer's own title.
    expect(cropPhotoFor(['Tomato', 'Fresh mango'])?.file, 'tomato');
    expect(cropPhotoFor([null, '', 'Something else']), isNull);
  });

  test('every ready-made photo has a credit and a file', () {
    for (final photo in cropPhotos.values) {
      expect(photo.credit.trim(), isNotEmpty, reason: photo.name);
      expect(File('assets/images/crops/${photo.file}.jpg').existsSync(), isTrue, reason: photo.name);
    }
  }, testOn: 'vm');
}
