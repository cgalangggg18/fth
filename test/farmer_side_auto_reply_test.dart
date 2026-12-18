import 'package:farmm/models/conversation_models.dart';
import 'package:farmm/widgets/chat/farmer_auto_reply.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const farmer = 'f1';
  final start = DateTime(2026, 12, 18, 4, 0);
  ChatMessage msg(int id, String sender, String body, int minutes) =>
      ChatMessage(id: id, senderId: sender, body: body, createdAt: start.add(Duration(minutes: minutes)));
  List<int> repliedTo(List<ChatMessage> messages) => [
        for (final r in FarmerAutoReply.farmerSideReplies(
          messages: messages,
          isFarmer: (m) => m.senderId == farmer,
          farmerName: 'Juan',
        ))
          r.afterMessageId,
      ];

  test('the first buyer message while the farmer is away gets the reply, once', () {
    expect(repliedTo([msg(1, 'b1', 'Hi', 21), msg(2, 'b1', 'H', 28), msg(3, 'b1', 'oki', 28)]), [1]);
  });

  test('no reply when the farmer wrote within 15 minutes', () {
    expect(repliedTo([msg(1, farmer, 'Hello', 0), msg(2, 'b1', 'Hi', 10)]), isEmpty);
  });

  test('after the farmer writes and goes quiet again, the next message gets one', () {
    expect(
      repliedTo([msg(1, 'b1', 'Hi', 0), msg(2, farmer, 'Yes?', 5), msg(3, 'b1', 'Price?', 60)]),
      [1, 3],
    );
  });

  test('the order summary and cancel reason from the app get no reply', () {
    expect(
      repliedTo([
        msg(1, 'b1', 'Hi! I just placed an order on AniHatid:\n• Order #12', 0),
        msg(2, 'b1', 'I cancelled order #12. Reason: changed my mind', 1),
        msg(3, 'b1', 'Is it ready?', 2),
      ]),
      [3],
    );
  });

  test('the reply text matches what the buyer saw', () {
    final replies = FarmerAutoReply.farmerSideReplies(
      messages: [msg(1, 'b1', 'How much per kg?', 0)],
      isFarmer: (m) => m.senderId == farmer,
      farmerName: 'Juan',
    );
    expect(replies.single.text, FarmerAutoReply.textFor('Juan', 'How much per kg?'));
  });
}
