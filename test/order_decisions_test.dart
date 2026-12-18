import 'package:farmm/models/conversation_models.dart';
import 'package:farmm/models/farmer_order_model.dart';
import 'package:farmm/services/order_decisions.dart';
import 'package:flutter_test/flutter_test.dart';

// The farmer's Accept / Decline chat message and the buyer app's reading of
// it must agree.

FarmerOrderModel _order() => FarmerOrderModel.fromJson({
      'order_id': 12,
      'buyer_id': 9,
      'reservation_status': 'reserved',
      'delivery_status': 'awaiting_trip',
      'items': [
        {'calendar_id': 5, 'crop_name': 'Tomato', 'quantity_kg': '10.00', 'price_per_kg': '50.00'},
      ],
    });

ChatMessage _msg(String body) => ChatMessage.fromJson({'message_id': 1, 'sender_id': 7, 'body': body});

void main() {
  test('an accept message is read as accepted for the same order', () {
    final parsed = OrderDecisionMessages.parse(_msg(OrderDecisionMessages.accepted(_order())));
    expect(parsed, isNotNull);
    expect(parsed!.$1, '12');
    expect(parsed.$2.decision, OrderDecision.accepted);
    expect(parsed.$2.reason, isNull);
  });

  test('a decline message carries its reason', () {
    final parsed = OrderDecisionMessages.parse(_msg(OrderDecisionMessages.declined(_order(), 'Not enough stock')));
    expect(parsed!.$1, '12');
    expect(parsed.$2.decision, OrderDecision.declined);
    expect(parsed.$2.reason, 'Not enough stock');
  });

  test('ordinary chat messages are not answers', () {
    expect(OrderDecisionMessages.parse(_msg('Hi! Is order #12 ready?')), isNull);
    expect(OrderDecisionMessages.parse(_msg('Hi! I just placed an order on AniHatid:')), isNull);
  });
}
