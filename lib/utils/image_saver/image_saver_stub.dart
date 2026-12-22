import 'image_saver_common.dart';
export 'image_saver_common.dart';

/// Returns a confirmation message for the SnackBar.
Future<String> saveImageFromUrl(String url, {required String baseName}) async {
  throw const ImageSaveException('Saving images is not supported on this platform.');
}
