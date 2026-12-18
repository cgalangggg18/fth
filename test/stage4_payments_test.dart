import 'package:farmm/models/buyer_order.dart';
import 'package:farmm/models/notification_model.dart';
import 'package:farmm/services/payout_service.dart';
import 'package:farmm/utils/delivery_estimate.dart';
import 'package:flutter_test/flutter_test.dart';

// Shapes from API_GUIDE.md (fth-web-v3): the Buyer's v3 Order with
// `payment`, the notifications inbox, the payout number and payouts.
Map<String, dynamic> _order(String status, {Map<String, dynamic> extra = const {}}) => {
      'order_id': 140, 'version': 3, 'status': status, 'listing_id': 5, 'crop_name': 'Tomato',
      'fulfilment': 'mover', 'quantity_kg': 100.0, 'agreed_price_per_kg': 42.0,
      'produce_total': 4200.0, 'delivery_fee': 715.0, 'total': 4915.0, 'pickup_date': '2026-12-20',
      'has_arrival_photo': true, 'pay_by': '2026-12-21T08:00:00Z', 'payment': null,
      'problem_kind': null, 'problem_settled_at': null, 'payment_overdue_at': null,
      ...extra,
    };

void main() {
  group('paying for an arrived order', () {
    test('arrived and unpaid asks to pay', () {
      final o = BuyerOrder.fromJson(_order('arrived'));
      expect(orderAwaitsPayment(o), isTrue);
      expect(o.hasArrivalPhoto, isTrue);
      expect(o.problemWaiting, isFalse);
    });

    test('a pending GCash payment still asks to pay (continue)', () {
      final o = BuyerOrder.fromJson(_order('arrived', extra: {
        'payment': {'payment_id': 9, 'status': 'pending', 'amount': 4915.0, 'checkout_url': 'https://checkout.example/x'},
      }));
      expect(orderAwaitsPayment(o), isTrue);
      expect(o.paymentStatus, 'pending');
      expect(o.checkoutUrl, 'https://checkout.example/x');
    });

    test('a succeeded payment no longer asks to pay', () {
      final o = BuyerOrder.fromJson(_order('arrived', extra: {
        'payment': {'payment_id': 9, 'status': 'succeeded', 'amount': 4915.0, 'checkout_url': null},
      }));
      expect(o.paymentSucceeded, isTrue);
      expect(orderAwaitsPayment(o), isFalse);
    });

    test('a reported problem pauses paying until Staff settle it', () {
      final waiting = BuyerOrder.fromJson(_order('arrived', extra: {'problem_kind': 'damaged', 'pay_by': null}));
      expect(waiting.problemWaiting, isTrue);
      expect(orderAwaitsPayment(waiting), isFalse);

      final settled = BuyerOrder.fromJson(_order('arrived', extra: {
        'problem_kind': 'damaged',
        'problem_settled_at': '2026-12-22T01:00:00Z',
        'total': 3000.0,
      }));
      expect(settled.problemWaiting, isFalse);
      expect(orderAwaitsPayment(settled), isTrue);
      expect(settled.total, 3000.0);
    });
  });

  test('an inbox notification about an order opens the order', () {
    final n = NotificationModel.fromServer({
      'notification_id': 31,
      'kind': 'order.payment_requested',
      'title': 'Order #140 arrived',
      'body': 'Please pay ₱4,915.00.',
      'data': {'order_id': 140, 'version': 3},
      'created_at': '2026-12-20T03:12:00Z',
      'read_at': null,
    })!;
    expect(n.id, 'server:31');
    expect(n.serverId, 31);
    expect(n.type, AlertType.order);
    expect(n.orderId, '140');
    expect(n.opensOrders, isTrue);
    expect(n.isRead, isFalse);

    final m = NotificationModel.fromServer({
      'notification_id': 32,
      'kind': 'message.received',
      'title': 'New message from Maria',
      'body': '',
      'data': {'conversation_id': 4},
      'created_at': '2026-12-20T03:13:00Z',
      'read_at': '2026-12-20T03:20:00Z',
    })!;
    expect(m.type, AlertType.message);
    expect(m.opensOrders, isFalse);
    expect(m.isRead, isTrue);
    expect(NotificationModel.fromServer({'kind': 'x'}), isNull);
  });

  test('payout number and payouts', () {
    final n = PayoutNumber.fromJson({
      'gcash_number': '+639171234567',
      'pending_change': {'gcash_number': '+639181234567', 'requested_at': '2026-12-15T02:00:00Z'},
    });
    expect(n.gcashNumber, '+639171234567');
    expect(n.pendingNumber, '+639181234567');
    expect(PayoutNumber.fromJson({'gcash_number': null, 'pending_change': null}).gcashNumber, isNull);

    final s = PayoutSummary.fromJson({
      'paid_out_total': 4200.0,
      'upcoming_total': 715,
      'payouts': [
        {'payout_id': 3, 'order_id': 140, 'kind': 'farmer', 'kind_label': 'Farmer Payout', 'amount': 4200.0,
         'currency': 'PHP', 'status': 'succeeded', 'status_label': 'Paid out', 'created_at': '2026-12-20T03:00:00Z'},
        {'payout_id': 4, 'order_id': 141, 'kind': 'delivery_fee', 'amount': '715.00', 'status': 'no_number'},
      ],
    });
    expect(s.paidOutTotal, 4200);
    expect(s.upcomingTotal, 715);
    expect(s.payouts.first.isPaidOut, isTrue);
    expect(s.payouts.last.needsNumber, isTrue);
    expect(s.payouts.last.amount, 715);
    expect(s.payouts.last.kindLabel, 'Delivery Fee Payout');
  });
}
