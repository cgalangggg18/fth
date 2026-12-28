import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart' show XFile;

import 'api_constants.dart';
import 'api_errors.dart';

/// One document Staff asked a farmer for (`POST /api/farmers/document-requests/`).
class DocumentRequest {
  final int requestId;
  final String label;
  final String message;
  final DateTime? requestedAt;

  const DocumentRequest({required this.requestId, required this.label, this.message = '', this.requestedAt});

  static DocumentRequest? tryParse(dynamic json) {
    if (json is! Map) return null;
    final raw = json['request_id'];
    final id = raw is int ? raw : int.tryParse('${raw ?? ''}');
    if (id == null) return null;
    final label = json['doc_type_label'];
    final message = json['message'];
    final at = json['requested_at'];
    return DocumentRequest(
      requestId: id,
      label: label is String && label.trim().isNotEmpty ? label.trim() : 'Document',
      message: message is String ? message.trim() : '',
      requestedAt: at is String ? DateTime.tryParse(at)?.toLocal() : null,
    );
  }
}

/// The answer of a call: [data] when it worked, otherwise [error].
class DocumentRequestsResult<T> {
  final T? data;
  final String? error;
  const DocumentRequestsResult.ok(T this.data) : error = null;
  const DocumentRequestsResult.fail(String this.error) : data = null;
  bool get success => error == null;
}

/// Staff can ask a farmer (often one who is not verified yet and so can't
/// log in) for more documents. These calls use the username and password in
/// the body instead of a login.
class DocumentRequestsService {
  DocumentRequestsService._();

  static const int maxBytes = 10 * 1024 * 1024;

  static String get _base => '${ApiConstants.baseUrl}/api/farmers';

  static const Map<String, String> _json = {'Content-Type': 'application/json', 'Accept': 'application/json'};

  static String _error(http.Response r, String fallback) {
    if (r.statusCode == 401) return 'Wrong username or password.';
    if (r.statusCode == 429) return 'Too many tries. Please wait a few minutes and try again.';
    if (r.statusCode == 503) return 'Uploads are not available right now. Please try again later.';
    return ApiErrors.messageInBody(r.body) ?? '$fallback (error ${r.statusCode})';
  }

  /// The farmer's waiting requests, oldest first.
  static Future<DocumentRequestsResult<List<DocumentRequest>>> list(String username, String password) async {
    try {
      final r = await http
          .post(Uri.parse('$_base/document-requests/'),
              headers: _json, body: jsonEncode({'username': username.trim(), 'password': password}))
          .timeout(const Duration(seconds: 60));
      if (r.statusCode != 200) return DocumentRequestsResult.fail(_error(r, 'Couldn\'t load the requests.'));
      final decoded = jsonDecode(r.body);
      final rows = decoded is Map && decoded['requests'] is List ? decoded['requests'] as List : const [];
      return DocumentRequestsResult.ok(rows.map(DocumentRequest.tryParse).whereType<DocumentRequest>().toList());
    } catch (e) {
      return DocumentRequestsResult.fail(ApiErrors.fromException(e));
    }
  }

  /// JPEG, PNG or PDF from the first bytes (the server checks them).
  static String contentTypeOf(Uint8List bytes) {
    if (bytes.length >= 4 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 5 && bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46 && bytes[4] == 0x2D) {
      return 'application/pdf';
    }
    return 'image/jpeg';
  }

  /// Uploads the file at [path] as the answer to [requestId]: an upload
  /// slot, the file itself, then the submit.
  static Future<DocumentRequestsResult<bool>> submit(
    String username,
    String password,
    int requestId,
    String path,
  ) async {
    try {
      final bytes = await XFile(path).readAsBytes();
      if (bytes.isEmpty) return const DocumentRequestsResult.fail('The file is empty.');
      if (bytes.length > maxBytes) return const DocumentRequestsResult.fail('The file is larger than 10 MB.');
      final type = contentTypeOf(bytes);
      final credentials = {'username': username.trim(), 'password': password};

      final slotResponse = await http
          .post(Uri.parse('$_base/v2/document-requests/$requestId/upload-url/'),
              headers: _json, body: jsonEncode({...credentials, 'content_type': type, 'size': bytes.length}))
          .timeout(const Duration(seconds: 60));
      if (slotResponse.statusCode != 200) {
        return DocumentRequestsResult.fail(_error(slotResponse, 'Couldn\'t start the upload.'));
      }
      final slot = jsonDecode(slotResponse.body);
      final url = slot is Map ? slot['upload_url']?.toString() : null;
      final token = slot is Map ? slot['upload_token']?.toString() : null;
      if (url == null || token == null) return const DocumentRequestsResult.fail(ApiErrors.unexpectedAnswer);

      final headers = <String, String>{'Content-Type': type};
      if (slot['upload_headers'] is Map) {
        (slot['upload_headers'] as Map).forEach((k, v) => headers['$k'] = '$v');
      }
      final put = await http.put(Uri.parse(url), headers: headers, body: bytes).timeout(const Duration(seconds: 60));
      if (put.statusCode != 200 && put.statusCode != 201) {
        return DocumentRequestsResult.fail('Couldn\'t upload the file (error ${put.statusCode}). Please try again.');
      }

      final done = await http
          .post(Uri.parse('$_base/v2/document-requests/$requestId/submit/'),
              headers: _json, body: jsonEncode({...credentials, 'upload_token': token}))
          .timeout(const Duration(seconds: 60));
      if (done.statusCode != 200) {
        if (done.statusCode == 409) return const DocumentRequestsResult.fail('This request is no longer waiting for a file.');
        if (done.statusCode == 404) return const DocumentRequestsResult.fail('This request was not found.');
        return DocumentRequestsResult.fail(_error(done, 'Couldn\'t send the file.'));
      }
      return const DocumentRequestsResult.ok(true);
    } catch (e) {
      return DocumentRequestsResult.fail(ApiErrors.fromException(e));
    }
  }
}
