/// Thrown when an image cannot be saved; [message] is shown to the user.
class ImageSaveException implements Exception {
  final String message;
  /// True when the user denied the photo library permission.
  final bool permissionDenied;
  const ImageSaveException(this.message, {this.permissionDenied = false});

  @override
  String toString() => message;
}

String fileExtensionFor(String? contentType, String url) {
  final type = (contentType ?? '').toLowerCase();
  if (type.contains('png')) return 'png';
  if (type.contains('webp')) return 'webp';
  if (type.contains('jpeg') || type.contains('jpg')) return 'jpg';
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  for (final ext in const ['png', 'webp', 'jpeg', 'jpg']) {
    if (path.endsWith('.$ext')) return ext == 'jpeg' ? 'jpg' : ext;
  }
  return 'jpg';
}
