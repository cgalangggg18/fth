import 'dart:js_interop';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;
import 'image_saver_common.dart';
export 'image_saver_common.dart';

/// Downloads [url] through the browser as a file. If the image host does not
/// allow the browser to read the file directly (CORS), the image is opened in
/// a new tab so the user can save it from there.
Future<String> saveImageFromUrl(String url, {required String baseName}) async {
  try {
    final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 60));
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
      throw ImageSaveException('Could not download the image (HTTP ${response.statusCode}).');
    }
    final contentType = response.headers['content-type'] ?? 'image/jpeg';
    final ext = fileExtensionFor(contentType, url);
    final blob = web.Blob(
      <JSAny>[response.bodyBytes.toJS].toJS,
      web.BlobPropertyBag(type: contentType),
    );
    final objectUrl = web.URL.createObjectURL(blob);
    final anchor = web.HTMLAnchorElement()
      ..href = objectUrl
      ..download = '$baseName.$ext'
      ..style.display = 'none';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    web.URL.revokeObjectURL(objectUrl);
    return 'Image downloaded to your Downloads folder.';
  } on ImageSaveException {
    rethrow;
  } catch (_) {
    web.window.open(url, '_blank');
    return 'Opened the image in a new tab. Right-click it and choose "Save image as…" to keep it.';
  }
}
