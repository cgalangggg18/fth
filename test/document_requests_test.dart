import 'dart:typed_data';

import 'package:farmm/services/document_requests_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a document request is read from the server answer', () {
    final r = DocumentRequest.tryParse({
      'request_id': 5,
      'doc_type': 6,
      'doc_type_label': 'National ID',
      'message': 'Please upload a clearer ID.',
      'requested_at': '2026-12-01T08:00:00Z',
    });
    expect(r, isNotNull);
    expect(r!.requestId, 5);
    expect(r.label, 'National ID');
    expect(r.message, 'Please upload a clearer ID.');
    expect(r.requestedAt, isNotNull);
  });

  test('rows without an id are skipped and a missing label gets a default', () {
    expect(DocumentRequest.tryParse({'doc_type_label': 'National ID'}), isNull);
    expect(DocumentRequest.tryParse('nope'), isNull);
    final r = DocumentRequest.tryParse({'request_id': '7'});
    expect(r!.requestId, 7);
    expect(r.label, 'Document');
    expect(r.message, '');
    expect(r.requestedAt, isNull);
  });

  test('the file type comes from its first bytes', () {
    expect(DocumentRequestsService.contentTypeOf(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D])), 'image/png');
    expect(DocumentRequestsService.contentTypeOf(Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D])), 'application/pdf');
    expect(DocumentRequestsService.contentTypeOf(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])), 'image/jpeg');
  });
}
