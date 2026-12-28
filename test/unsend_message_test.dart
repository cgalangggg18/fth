import 'package:farmm/models/conversation_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an unsent message has no text and cannot be unsent again', () {
    final m = ChatMessage.fromJson({
      'message_id': 55,
      'sender_id': 12,
      'body': '',
      'images': [],
      'unsent': true,
      'unsent_at': '2026-12-20T06:40:00Z',
      'unsend_until': null,
    });
    expect(m.unsent, isTrue);
    expect(m.canUnsend, isFalse);
  });

  test('a message can be unsent until unsend_until', () {
    final soon = DateTime.now().toUtc().add(const Duration(minutes: 10)).toIso8601String();
    final past = DateTime.now().toUtc().subtract(const Duration(minutes: 1)).toIso8601String();
    expect(ChatMessage.fromJson({'message_id': 1, 'body': 'Hi', 'unsend_until': soon}).canUnsend, isTrue);
    expect(ChatMessage.fromJson({'message_id': 2, 'body': 'Hi', 'unsend_until': past}).canUnsend, isFalse);
    // An older server sends no unsend_until: no Unsend offered.
    expect(ChatMessage.fromJson({'message_id': 3, 'body': 'Hi'}).canUnsend, isFalse);
  });
}
