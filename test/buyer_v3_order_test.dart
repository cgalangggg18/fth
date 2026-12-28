import 'package:farmm/localization/app_phrases.dart';
import 'package:farmm/models/buyer_order.dart';
import 'package:farmm/services/buyer_order_service.dart';
import 'package:farmm/utils/delivery_estimate.dart';
import 'package:flutter_test/flutter_test.dart';

// The Buyer view of the v3 Order object, as in API_GUIDE.md (fth-web-v3).
Map<String, dynamic> _v3(String status, {Map<String, dynamic> extra = const {}}) => {
      'order_id': 140, 'version': 3, 'status': status,
      'listing_id': 5, 'listing_title': 'Fresh tomatoes', 'listing_price_per_kg': 45.5,
      'crop_id': 7, 'crop_name': 'Tomato', 'farm_name': 'Green Acres',
      'buyer_id': 42, 'farmer_id': 12, 'is_preorder': false, 'fulfilment': 'mover',
      'quantity_kg': 100.0, 'agreed_price_per_kg': 42.0, 'produce_total': 4200.0,
      'distance_km': 30.0, 'delivery_fee': 715.0, 'total': 4915.0,
      'route_attribution': '© OpenStreetMap contributors',
      'pickup_date': status == 'proposed' ? null : '2026-12-20',
      'proposed_at': '2026-12-15T02:00:00Z', 'decline_reason': null,
      'has_arrival_photo': false, 'pay_by': null, 'mover': null, 'history': [],
      'payment': null, 'withdraw_free_until': null, 'unchosen_choice_open': false, 'unchosen_choice_until': null,
      ...extra,
    };

void main() {
  test('a v3 Order is read with its deal', () {
    final o = BuyerOrder.fromJson(_v3('proposed'));
    expect(o.isV3, isTrue);
    expect(o.id, 140);
    expect(o.pricePerKg, 42.0);
    expect(o.listingPricePerKg, 45.5);
    expect(o.total, 4915.0);
    expect(o.deliveryFee, 715.0);
    expect(o.distanceKm, 30.0);
    expect(o.farmerId, '12');
    expect(o.farmName, 'Green Acres');
    expect(o.createdAt, isNotNull);
    expect(o.canWithdraw, isTrue);
    expect(o.canCancel, isFalse); // v3 Orders are withdrawn, not cancelled
  });

  test('steps and labels follow the v3 status', () {
    expect(buyerOrderStep(BuyerOrder.fromJson(_v3('proposed'))), 0);
    expect(buyerOrderStatusLabel(BuyerOrder.fromJson(_v3('proposed'))), 'Waiting for the farmer');
    expect(buyerOrderStep(BuyerOrder.fromJson(_v3('accepted'))), 1);
    expect(buyerOrderStep(BuyerOrder.fromJson(_v3('picked_up'))), 2);
    expect(buyerOrderStep(BuyerOrder.fromJson(_v3('arrived'))), 3);
    expect(buyerOrderStep(BuyerOrder.fromJson(_v3('completed'))), 4);
    expect(buyerOrderStepsFor(BuyerOrder.fromJson(_v3('accepted'))), buyerV3OrderSteps);
    expect(orderDelivered(BuyerOrder.fromJson(_v3('completed'))), isTrue);
    for (final ended in ['declined', 'withdrawn', 'lapsed', 'cancelled', 'unpaid']) {
      expect(orderStopped(BuyerOrder.fromJson(_v3(ended))), isTrue, reason: ended);
    }
  });

  test('the buyer is asked to pay once it arrives, or once a pickup is collected', () {
    final arrived = BuyerOrder.fromJson(_v3('arrived', extra: {'pay_by': '2026-12-21T10:00:00+08:00'}));
    expect(orderAwaitsPayment(arrived), isTrue);
    expect(buyerOrderStatusLabel(arrived), 'Arrived: pay now');
    expect(arrived.payBy, isNotNull);
    final collected = BuyerOrder.fromJson(_v3('picked_up', extra: {'fulfilment': 'buyer_pickup'}));
    expect(orderAwaitsPayment(collected), isTrue);
    expect(buyerOrderStep(collected), 3);
    final onTheWay = BuyerOrder.fromJson(_v3('picked_up'));
    expect(orderAwaitsPayment(onTheWay), isFalse);
    expect(orderOnTheWay(onTheWay), isTrue);
    final reported = BuyerOrder.fromJson(_v3('arrived', extra: {'problem_kind': 'damaged'}));
    expect(orderAwaitsPayment(reported), isFalse);
  });

  test('withdrawing late gives a Violation', () {
    final accepted = BuyerOrder.fromJson(_v3('accepted', extra: {'withdraw_free_until': '2026-12-19T00:00:00+08:00'}));
    expect(accepted.withdrawGivesStrike(now: DateTime.parse('2026-12-18T12:00:00+08:00')), isFalse);
    expect(accepted.withdrawGivesStrike(now: DateTime.parse('2026-12-19T01:00:00+08:00')), isTrue);
    expect(BuyerOrder.fromJson(_v3('proposed')).withdrawGivesStrike(), isFalse);
  });

  test('the Mover holding the delivery and the decline reason are read', () {
    final moving = BuyerOrder.fromJson(_v3('accepted', extra: {'mover': {'name': 'FastHaul', 'user_id': 77}}));
    expect(moving.moverName, 'FastHaul');
    expect(moving.moverUserId, '77');
    final declined = BuyerOrder.fromJson(_v3('declined', extra: {'decline_reason': 'Not enough stock'}));
    expect(declined.declineReason, 'Not enough stock');
  });

  test('a quote and the standing are read', () {
    final q = V3Quote.fromJson({
      'listing_id': 5, 'quantity_kg': 100.0, 'agreed_price_per_kg': 42.0, 'fulfilment': 'mover',
      'produce_total': 4200.0, 'distance_km': 30.0, 'delivery_fee': 715.0, 'total': 4915.0,
      'route_attribution': '© OpenStreetMap contributors',
    });
    expect(q.total, 4915.0);
    expect(q.deliveryFee, 715.0);
    final standing = BuyerStanding.fromJson({
      'count': 1,
      'strikes': [
        {'strike_id': 4, 'order_id': 140, 'reason': 'late_payment', 'reason_label': 'Did not pay within 24 hours', 'note': '', 'created_at': '2026-12-18T02:00:00Z'},
      ],
      'unpaid_blocks': [
        {'order_id': 140, 'crop_name': 'Tomato'},
      ],
    });
    expect(standing.strikes.single.label, 'Did not pay within 24 hours');
    expect(standing.blocked, isTrue);
  });

  test('new phrases are in the phrase map, not the date words', () {
    for (final english in ['Accept this order?', 'Send these orders?', 'Waiting for the farmer to accept', 'Violations']) {
      expect(appPhrases['fil']!.containsKey(english), isTrue, reason: english);
      expect(appPhrases['pam']!.containsKey(english), isTrue, reason: english);
    }
    expect(translatePhrase('December 2026', 'fil'), 'Disyembre 2026');
  });
}
