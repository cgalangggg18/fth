import 'dart:convert';
import 'dart:typed_data';

import 'package:farmm/utils/photo_privacy.dart';
import 'package:flutter_test/flutter_test.dart';

// removePhotoLocation() must wipe the GPS position a phone camera writes
// into a photo, and nothing else. These tests build a tiny JPEG by hand:
//   FF D8 | APP1 "Exif" (Orientation + GPS) | APP1 XMP | DQT | SOS + data | FF D9

/// Writes numbers in the byte order of the TIFF being built.
class _Tiff {
  _Tiff(this.littleEndian);
  final bool littleEndian;
  final List<int> bytes = [];

  void u16(int v) => bytes.addAll(littleEndian ? [v & 0xFF, v >> 8] : [v >> 8, v & 0xFF]);
  void u32(int v) => bytes.addAll(littleEndian
      ? [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]
      : [(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF]);

  /// One 12-byte directory entry whose value fits in its last 4 bytes.
  void entryShort(int tag, int value) {
    u16(tag);
    u16(3); // SHORT
    u32(1);
    u16(value);
    u16(0);
  }

  void entryLong(int tag, int value) {
    u16(tag);
    u16(4); // LONG
    u32(1);
    u32(value);
  }

  void entryAscii(int tag, String oneLetter) {
    u16(tag);
    u16(2); // ASCII
    u32(2);
    bytes.addAll([oneLetter.codeUnitAt(0), 0, 0, 0]);
  }

  void entryRationals(int tag, int offset) {
    u16(tag);
    u16(5); // RATIONAL
    u32(3);
    u32(offset);
  }

  void rationals(List<int> wholeNumbers) {
    for (final n in wholeNumbers) {
      u32(n);
      u32(1);
    }
  }
}

const int _gpsDirectoryOffset = 38;
const int _latitudeOffset = 92;
const int _longitudeOffset = 116;

/// EXIF data with Orientation = 6 and a GPS position of 15°8'30" N, 120°35'45" E.
List<int> _exifTiff({required bool littleEndian}) {
  final t = _Tiff(littleEndian);
  t.bytes.addAll(littleEndian ? [0x49, 0x49] : [0x4D, 0x4D]);
  t.u16(42);
  t.u32(8); // first directory right after this header

  // Directory 0 (offset 8): Orientation and the pointer to the GPS directory.
  t.u16(2);
  t.entryShort(0x0112, 6);
  t.entryLong(0x8825, _gpsDirectoryOffset);
  t.u32(0);
  expect(t.bytes.length, _gpsDirectoryOffset);

  // GPS directory.
  t.u16(4);
  t.entryAscii(0x0001, 'N');
  t.entryRationals(0x0002, _latitudeOffset);
  t.entryAscii(0x0003, 'E');
  t.entryRationals(0x0004, _longitudeOffset);
  t.u32(0);
  expect(t.bytes.length, _latitudeOffset);

  t.rationals([15, 8, 30]);
  expect(t.bytes.length, _longitudeOffset);
  t.rationals([120, 35, 45]);
  return t.bytes;
}

List<int> _segment(int marker, List<int> payload) {
  final length = payload.length + 2;
  return [0xFF, marker, length >> 8, length & 0xFF, ...payload];
}

const List<int> _exifHeader = [0x45, 0x78, 0x69, 0x66, 0, 0]; // "Exif\0\0"
const String _xmpText = 'http://ns.adobe.com/xap/1.0/\u0000<x:xmpmeta exif:GPSLatitude="15,8.5N"/>';
final List<int> _quantTable = _segment(0xDB, List<int>.filled(65, 7));
// Start of scan, a few "picture" bytes (with an FF 00 pair, as real data has), end of image.
const List<int> _picture = [0xFF, 0xDA, 0x00, 0x02, 0x11, 0x22, 0xFF, 0x00, 0x33, 0xFF, 0xD9];

Uint8List _jpeg({bool littleEndian = true, bool withExif = true, bool withXmp = true}) {
  return Uint8List.fromList([
    0xFF, 0xD8,
    if (withExif) ..._segment(0xE1, [..._exifHeader, ..._exifTiff(littleEndian: littleEndian)]),
    if (withXmp) ..._segment(0xE1, latin1.encode(_xmpText)),
    ..._quantTable,
    ..._picture,
  ]);
}

/// What a photo viewer would find in the EXIF data of [jpeg].
({int? orientation, int? gpsEntries, List<int> tiff}) _readExif(Uint8List jpeg) {
  // The EXIF segment is the first one in these test files.
  expect(jpeg.sublist(0, 4), [0xFF, 0xD8, 0xFF, 0xE1]);
  expect(jpeg.sublist(6, 12), _exifHeader);
  final length = (jpeg[4] << 8) | jpeg[5];
  final tiff = jpeg.sublist(12, 4 + length);
  final little = tiff[0] == 0x49;
  int u16(int at) => little ? tiff[at] | (tiff[at + 1] << 8) : (tiff[at] << 8) | tiff[at + 1];
  int u32(int at) => little
      ? tiff[at] | (tiff[at + 1] << 8) | (tiff[at + 2] << 16) | (tiff[at + 3] << 24)
      : (tiff[at] << 24) | (tiff[at + 1] << 16) | (tiff[at + 2] << 8) | tiff[at + 3];

  int? orientation;
  int? gpsEntries;
  final directory = u32(4);
  for (var i = 0; i < u16(directory); i++) {
    final entry = directory + 2 + i * 12;
    if (u16(entry) == 0x0112) orientation = u16(entry + 8);
    if (u16(entry) == 0x8825) gpsEntries = u16(u32(entry + 8));
  }
  return (orientation: orientation, gpsEntries: gpsEntries, tiff: tiff);
}

bool _contains(List<int> haystack, List<int> needle) {
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    var same = true;
    for (var j = 0; j < needle.length && same; j++) {
      same = haystack[i + j] == needle[j];
    }
    if (same) return true;
  }
  return false;
}

void main() {
  for (final littleEndian in [true, false]) {
    final order = littleEndian ? 'Intel (II)' : 'Motorola (MM)';

    test('the test photo really has GPS and Orientation - $order', () {
      final before = _readExif(_jpeg(littleEndian: littleEndian));
      expect(before.orientation, 6);
      expect(before.gpsEntries, 4);
    });

    test('GPS is removed and Orientation is kept - $order', () {
      final original = _jpeg(littleEndian: littleEndian);
      final cleaned = removePhotoLocation(original);
      final after = _readExif(cleaned);

      expect(after.orientation, 6, reason: 'the photo must still be shown the right way up');
      expect(after.gpsEntries, 0, reason: 'no GPS tags may be left');
      // The latitude, longitude and N/E letters themselves are blanked too.
      expect(after.tiff.sublist(_gpsDirectoryOffset), everyElement(0));
    });

    test('the camera data keeps its size and position - $order', () {
      final original = _jpeg(littleEndian: littleEndian, withXmp: false);
      final cleaned = removePhotoLocation(original);
      expect(cleaned.length, original.length);
      // Everything before the GPS directory is untouched.
      expect(cleaned.sublist(0, 12 + _gpsDirectoryOffset), original.sublist(0, 12 + _gpsDirectoryOffset));
    });
  }

  test('the XMP block (which can repeat the GPS position) is dropped', () {
    final original = _jpeg();
    expect(_contains(original, latin1.encode('ns.adobe.com/xap')), isTrue);
    final cleaned = removePhotoLocation(original);
    expect(_contains(cleaned, latin1.encode('ns.adobe.com/xap')), isFalse);
    expect(_contains(cleaned, latin1.encode('GPSLatitude')), isFalse);
  });

  test('the picture itself is not changed', () {
    final cleaned = removePhotoLocation(_jpeg());
    expect(cleaned.sublist(0, 2), [0xFF, 0xD8]);
    expect(cleaned.sublist(cleaned.length - _picture.length), _picture);
    expect(_contains(cleaned, _quantTable), isTrue);
  });

  test('the original bytes are never modified', () {
    final original = _jpeg();
    final copy = Uint8List.fromList(original);
    removePhotoLocation(original);
    expect(original, copy);
  });

  test('cleaning twice gives the same file', () {
    final once = removePhotoLocation(_jpeg());
    expect(removePhotoLocation(once), once);
  });

  test('a JPEG without camera data comes back as the same object', () {
    final plain = _jpeg(withExif: false, withXmp: false);
    expect(identical(removePhotoLocation(plain), plain), isTrue);
  });

  test('a file that is not a JPEG comes back unchanged', () {
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3]);
    expect(identical(removePhotoLocation(png), png), isTrue);
    final empty = Uint8List(0);
    expect(identical(removePhotoLocation(empty), empty), isTrue);
  });

  test('a damaged JPEG comes back unchanged instead of crashing', () {
    final whole = _jpeg();

    // Cut off in the middle of the EXIF segment.
    final cutShort = Uint8List.fromList(whole.sublist(0, 40));
    expect(identical(removePhotoLocation(cutShort), cutShort), isTrue);

    // A segment that claims to be longer than the file.
    final badLength = Uint8List.fromList(whole)
      ..[4] = 0xFF
      ..[5] = 0xFF;
    expect(identical(removePhotoLocation(badLength), badLength), isTrue);

    // Garbage where a segment marker should be.
    final noMarker = Uint8List.fromList([0xFF, 0xD8, 0x12, 0x34, 0x56, 0x78, 0x9A]);
    expect(identical(removePhotoLocation(noMarker), noMarker), isTrue);
  });

  test('a GPS pointer that leads outside the file is left alone', () {
    final original = _jpeg(withXmp: false);
    // Entry 2 of directory 0 is the GPS pointer; its value is at TIFF offset 30.
    final broken = Uint8List.fromList(original)
      ..[12 + 30] = 0xFF
      ..[12 + 31] = 0xFF;
    final cleaned = removePhotoLocation(broken);
    expect(cleaned, broken);
  });
}
