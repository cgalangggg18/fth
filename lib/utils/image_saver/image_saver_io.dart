import 'dart:io' show Platform;
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'image_saver_common.dart';
export 'image_saver_common.dart';

/// Downloads [url] and saves it to the photo gallery, asking for permission
/// first. Returns a confirmation message for the SnackBar.
Future<String> saveImageFromUrl(String url, {required String baseName}) async {
  if (!(Platform.isAndroid || Platform.isIOS || Platform.isMacOS || Platform.isWindows)) {
    throw const ImageSaveException('Saving images is not supported on this device.');
  }

  var allowed = await Gal.hasPermission();
  if (!allowed) allowed = await Gal.requestPermission();
  if (!allowed) {
    throw const ImageSaveException(
      'Permission to save photos was denied. Allow photo access for this app in your device settings.',
      permissionDenied: true,
    );
  }

  final http.Response response;
  try {
    response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 60));
  } catch (_) {
    throw const ImageSaveException('Could not download the image. Check your connection and try again.');
  }
  if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
    throw ImageSaveException('Could not download the image (HTTP ${response.statusCode}).');
  }

  final ext = fileExtensionFor(response.headers['content-type'], url);
  try {
    await Gal.putImageBytes(response.bodyBytes, name: '$baseName.$ext');
  } on GalException catch (e) {
    throw ImageSaveException('Could not save the image: ${e.type.message}');
  }
  return Platform.isWindows ? 'Image saved to your Pictures folder.' : 'Image saved to your gallery.';
}
