import 'package:file_picker/file_picker.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../localization/app_phrases.dart';

/// A document image chosen by the user from the camera, gallery or files.
///
/// [path] is a local file path on mobile/desktop and a blob URL on web, so it
/// works with the existing `Image.file` / `Image.network` previews and with
/// `XFile(path).readAsBytes()` used by the upload code.
class PickedDocument {
  final String path;
  final String name;
  final int sizeBytes;

  const PickedDocument({required this.path, required this.name, required this.sizeBytes});
}

/// Shared "Take Photo / Choose from Gallery / Upload File" chooser used by every
/// document slot in Farmer, Bulk Buyer and Logistics registration.
class DocumentSourcePicker {
  DocumentSourcePicker._();

  /// Backend limit for registration documents (farmers/r2.py MAX_UPLOAD_BYTES).
  static const int maxBytes = 10 * 1024 * 1024;

  /// Image types the registration upload endpoints accept.
  static const List<String> allowedExtensions = ['jpg', 'jpeg', 'png'];

  static final ImagePicker _imagePicker = ImagePicker();

  /// Shows the source chooser and returns the picked document, or null if the
  /// user cancelled. Errors (too large, wrong type, no camera) are shown as a
  /// SnackBar on [context].
  static Future<PickedDocument?> pick(
    BuildContext context, {
    required String title,
    Color accentColor = const Color(0xFF4CAF50),
    bool selfie = false,
  }) async {
    final source = await showModalBottomSheet<_Source>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TrText(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              TrText(
                'JPG or PNG, up to 10 MB. Make sure the whole document is clear and readable.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: Icon(Icons.photo_camera_outlined, color: accentColor),
                title: const TrText('Take Photo (Camera)'),
                onTap: () => Navigator.pop(sheetContext, _Source.camera),
              ),
              ListTile(
                leading: Icon(Icons.photo_library_outlined, color: accentColor),
                title: const TrText('Choose from Gallery'),
                onTap: () => Navigator.pop(sheetContext, _Source.gallery),
              ),
              ListTile(
                leading: Icon(Icons.upload_file_outlined, color: accentColor),
                title: const TrText('Upload File'),
                onTap: () => Navigator.pop(sheetContext, _Source.file),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !context.mounted) return null;

    try {
      final picked = source == _Source.file ? await _pickFromFiles() : await _pickImage(source, selfie: selfie);
      if (picked == null || !context.mounted) return null;

      final ext = picked.name.split('.').last.toLowerCase();
      if (!allowedExtensions.contains(ext)) {
        _showError(context, 'Please choose a JPG or PNG image.');
        return null;
      }
      if (picked.sizeBytes > maxBytes) {
        _showError(context, 'File size exceeds the maximum allowed size of 10 MB.');
        return null;
      }
      return picked;
    } catch (e) {
      debugPrint('DocumentSourcePicker error: $e');
      if (context.mounted) {
        _showError(
          context,
          source == _Source.camera
              ? 'Could not open the camera. Try "Choose from Gallery" or "Upload File" instead.'
              : 'Could not open the selected file. Please try again.',
        );
      }
      return null;
    }
  }

  static Future<PickedDocument?> _pickImage(_Source source, {bool selfie = false}) async {
    // Photos are made smaller right away (about 0.3-1 MB instead of 3-10 MB)
    // so they upload on slow mobile data; 1600 px keeps the words on an ID
    // or permit easy to read.
    final XFile? image = await _imagePicker.pickImage(
      source: source == _Source.camera ? ImageSource.camera : ImageSource.gallery,
      preferredCameraDevice: selfie ? CameraDevice.front : CameraDevice.rear,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (image == null) return null;
    final length = await image.length();
    var name = image.name;
    if (!name.contains('.')) name = '$name.jpg';
    return PickedDocument(path: image.path, name: name, sizeBytes: length);
  }

  static Future<PickedDocument?> _pickFromFiles() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
      allowMultiple: false,
      // On web the blob URL used as `path` is only created when bytes are loaded.
      withData: kIsWeb,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    final path = file.path;
    if (path == null || path.isEmpty) return null;
    return PickedDocument(path: path, name: file.name, sizeBytes: file.size);
  }

  static void _showError(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: TrText(message), backgroundColor: Colors.red.shade700),
    );
  }
}

enum _Source { camera, gallery, file }
