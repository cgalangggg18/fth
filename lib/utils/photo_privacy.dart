import 'dart:typed_data';
import 'package:flutter/foundation.dart';

// Phone cameras write the exact GPS position into every photo ("geotag").
// Buyers receive crop and growth-stage photos as files, so an untouched photo
// would give away where the farm (or the farmer's home) is, although the app
// only ever shows the barangay and town. removePhotoLocation() wipes that
// position from a JPEG before it is uploaded.
//
// A JPEG file is a list of segments:
//   FF D8                       start of image
//   FF E1 <length> Exif\0\0 ... camera data (EXIF), stored as a small TIFF
//   FF E1 <length> http://ns.adobe.com/xap/1.0/\0 ...   XMP (can repeat the GPS)
//   ...
//   FF DA ...                   the picture itself, up to the end of the file
// Inside EXIF, the tag 0x8825 points to a "GPS directory": a list of entries
// (latitude, longitude, altitude, time...). Every entry is blanked and the
// list is set to empty. The picture and every other tag (Orientation, date,
// camera model) are left exactly as they were.

const int _markerApp1 = 0xE1;
const int _markerStartOfScan = 0xDA;
const int _markerEndOfImage = 0xD9;
const int _tagGpsInfo = 0x8825;

const List<int> _exifHeader = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00]; // "Exif\0\0"
const String _xmpHeader = 'http://ns.adobe.com/xap/1.0/';
const String _xmpExtensionHeader = 'http://ns.adobe.com/xmp/extension/';

/// Bytes per value for each EXIF data type (index = type number, 1..12).
const List<int> _typeSizes = [0, 1, 1, 2, 4, 8, 1, 1, 2, 4, 8, 4, 8];

/// Returns [bytes] without the GPS position a camera stored in it.
///
/// Only JPEG files are changed. Anything else, and any JPEG that can't be
/// read safely, comes back exactly as it was given (the photo must still
/// upload; a broken photo would be worse than an unchanged one).
Uint8List removePhotoLocation(Uint8List bytes) {
  try {
    return _withoutLocation(bytes) ?? bytes;
  } catch (e) {
    debugPrint('removePhotoLocation: photo left unchanged ($e)');
    return bytes;
  }
}

/// The cleaned file, or null when [bytes] is not a JPEG this code can follow.
Uint8List? _withoutLocation(Uint8List bytes) {
  final isJpeg = bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8;
  if (!isJpeg) return null;

  final out = BytesBuilder(copy: false);
  out.add(Uint8List.sublistView(bytes, 0, 2));
  var changed = false;
  var pos = 2;

  while (pos + 4 <= bytes.length) {
    if (bytes[pos] != 0xFF) return null; // not at a segment start: give up
    final marker = bytes[pos + 1];

    if (marker == 0xFF) {
      pos++; // a padding byte before the real marker
      changed = true;
      continue;
    }
    if (marker == _markerStartOfScan || marker == _markerEndOfImage) {
      // The picture data starts here; nothing after it holds camera tags.
      out.add(Uint8List.sublistView(bytes, pos));
      return changed ? out.toBytes() : bytes;
    }
    final hasNoLength = marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7);
    if (hasNoLength) {
      out.add(Uint8List.sublistView(bytes, pos, pos + 2));
      pos += 2;
      continue;
    }

    // The length counts its own two bytes but not the two marker bytes.
    final length = (bytes[pos + 2] << 8) | bytes[pos + 3];
    final end = pos + 2 + length;
    if (length < 2 || end > bytes.length) return null;

    final isApp1 = marker == _markerApp1;
    final isXmp = isApp1 &&
        (_startsWithText(bytes, pos + 4, end, _xmpHeader) ||
            _startsWithText(bytes, pos + 4, end, _xmpExtensionHeader));
    if (isXmp) {
      changed = true; // XMP dropped: it can repeat the GPS position as text
    } else if (isApp1 && _startsWith(bytes, pos + 4, end, _exifHeader)) {
      final segment = Uint8List.fromList(Uint8List.sublistView(bytes, pos, end));
      // The TIFF data starts after FF E1, the length and "Exif\0\0".
      if (_clearGpsDirectory(segment, 4 + _exifHeader.length)) changed = true;
      out.add(segment);
    } else {
      out.add(Uint8List.sublistView(bytes, pos, end));
    }
    pos = end;
  }
  return null; // the file ended before the picture data: not a complete JPEG
}

bool _startsWith(Uint8List bytes, int start, int end, List<int> prefix) {
  if (start + prefix.length > end) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[start + i] != prefix[i]) return false;
  }
  return true;
}

bool _startsWithText(Uint8List bytes, int start, int end, String text) =>
    _startsWith(bytes, start, end, text.codeUnits);

/// Blanks the GPS directory of the EXIF data in [segment], whose TIFF part
/// starts at [tiff]. Returns true if there was GPS data to blank.
bool _clearGpsDirectory(Uint8List segment, int tiff) {
  if (segment.length < tiff + 8) return false;
  final bool littleEndian;
  if (segment[tiff] == 0x49 && segment[tiff + 1] == 0x49) {
    littleEndian = true; // "II" (Intel)
  } else if (segment[tiff] == 0x4D && segment[tiff + 1] == 0x4D) {
    littleEndian = false; // "MM" (Motorola)
  } else {
    return false;
  }

  int read16(int at) => littleEndian ? segment[at] | (segment[at + 1] << 8) : (segment[at] << 8) | segment[at + 1];
  int read32(int at) => littleEndian
      ? segment[at] | (segment[at + 1] << 8) | (segment[at + 2] << 16) | (segment[at + 3] << 24)
      : (segment[at] << 24) | (segment[at + 1] << 16) | (segment[at + 2] << 8) | segment[at + 3];
  if (read16(tiff + 2) != 42) return false; // every TIFF has this number here

  // Every offset in a TIFF counts from its first byte. A directory is a
  // 2-byte entry count followed by 12-byte entries:
  //   tag (2) | data type (2) | number of values (4) | value or its offset (4)
  final firstDirectory = tiff + read32(tiff + 4);
  if (firstDirectory + 2 > segment.length) return false;
  final entryCount = read16(firstDirectory);

  var gpsDirectory = -1;
  for (var i = 0; i < entryCount; i++) {
    final entry = firstDirectory + 2 + i * 12;
    if (entry + 12 > segment.length) return false;
    if (read16(entry) == _tagGpsInfo) {
      gpsDirectory = tiff + read32(entry + 8);
      break;
    }
  }
  if (gpsDirectory < 0 || gpsDirectory + 2 > segment.length) return false;

  final gpsCount = read16(gpsDirectory);
  if (gpsCount == 0) return false;
  for (var i = 0; i < gpsCount; i++) {
    final entry = gpsDirectory + 2 + i * 12;
    if (entry + 12 > segment.length) break;
    final type = read16(entry + 2);
    final size = (type < _typeSizes.length ? _typeSizes[type] : 1) * read32(entry + 4);
    // Values longer than 4 bytes (latitude, longitude...) are stored elsewhere.
    if (size > 4) {
      final valueStart = tiff + read32(entry + 8);
      final valueEnd = valueStart + size;
      if (valueStart >= tiff && valueEnd <= segment.length) segment.fillRange(valueStart, valueEnd, 0);
    }
    segment.fillRange(entry, entry + 12, 0);
  }
  // An empty directory: readers now find no GPS tags at all.
  segment[gpsDirectory] = 0;
  segment[gpsDirectory + 1] = 0;
  return true;
}
