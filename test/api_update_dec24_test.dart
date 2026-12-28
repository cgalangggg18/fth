import 'package:farmm/models/account_strike.dart';
import 'package:farmm/models/buyer_farmer_profile.dart';
import 'package:farmm/models/buyer_order.dart';
import 'package:farmm/models/farmer_listing_model.dart';
import 'package:farmm/models/farmer_order_model.dart';
import 'package:farmm/models/notification_model.dart';
import 'package:farmm/models/order_history.dart';
import 'package:farmm/services/auth_service.dart';
import 'package:farmm/services/buyer_order_service.dart';
import 'package:farmm/services/logistics_service.dart';
import 'package:farmm/utils/delivery_estimate.dart';
import 'package:flutter_test/flutter_test.dart';

// The backend's changes of 2026-12-21 to 2026-12-24 (MOBILE_API_CHANGELOG.md).

Map<String, dynamic> _order(String status, {List<Map<String, dynamic>>? actions}) => {
      'order_id': 140,
      'version': 3,
      'status': status,
      'fulfilment': 'mover',
      'actions': ?actions,
    };

Map<String, dynamic> _action(String name, {bool available = true, String? code, String? text, String? kind, String? at}) => {
      'action': name,
      'available': available,
      'reason': code == null ? null : {'code': code, 'text': text},
      'deadline': kind == null ? null : {'kind': kind, 'at': at},
      'consequence': null,
    };

void main() {
  group('actions', () {
    test('the server\'s list decides the buyer\'s buttons, not the status', () {
      final o = BuyerOrder.fromJson(_order('arrived', actions: [
        _action('pay', kind: 'pay_by', at: '2026-12-17T08:00:00Z'),
        _action('report_problem', available: false, code: 'payment_in_progress', text: 'Wait.'),
      ]));
      expect(orderAwaitsPayment(o), isTrue);
      expect(o.payBy!.toUtc(), DateTime.utc(2026, 12, 17, 8));
      expect(o.actions!.can('report_problem'), isFalse);
      expect(o.actions!['report_problem']!.reasonText, 'Wait.');
      expect(o.canWithdraw, isFalse);

      // Nothing listed: nothing can be done, whatever the status says.
      final none = BuyerOrder.fromJson(_order('arrived', actions: []));
      expect(orderAwaitsPayment(none), isFalse);
      expect(BuyerOrder.fromJson(_order('accepted', actions: [])).canWithdraw, isFalse);
    });

    test('without a list the status decides, as before', () {
      expect(orderAwaitsPayment(BuyerOrder.fromJson(_order('arrived'))), isTrue);
      expect(BuyerOrder.fromJson(_order('accepted')).canWithdraw, isTrue);
      expect(FarmerOrderModel.fromJson(_order('proposed')).needsAnswer, isTrue);
    });

    test('withdrawing late gives a Violation from the server\'s time on', () {
      final o = BuyerOrder.fromJson(_order('accepted', actions: [
        _action('withdraw', kind: 'free_until', at: '2026-12-20T16:00:00Z'),
      ]));
      expect(o.withdrawGivesStrike(now: DateTime.utc(2026, 12, 20, 15, 59)), isFalse);
      expect(o.withdrawGivesStrike(now: DateTime.utc(2026, 12, 20, 16)), isTrue);
    });

    test('the farmer', () {
      final o = FarmerOrderModel.fromJson(_order('proposed', actions: [_action('accept'), _action('decline')]));
      expect(o.needsAnswer, isTrue);
      expect(o.canMarkPickedUp, isFalse);
      expect(FarmerOrderModel.fromJson(_order('accepted', actions: [_action('picked_up')])).canMarkPickedUp, isTrue);
      expect(FarmerOrderModel.fromJson(_order('picked_up', actions: [_action('arrived')])).canMarkArrived, isTrue);
    });

    test('the logistics company', () {
      final d = LogisticsDelivery.tryParse({
        'order_id': 31,
        'delivery_id': 3,
        'status': 'accepted',
        'trip_id': 7,
        'actions': [
          _action('picked_up'),
          _action('give_back', kind: 'free_until', at: '2026-12-20T16:00:00Z'),
        ],
      })!;
      expect(d.canMarkPickedUp, isTrue);
      expect(d.canRelease, isTrue);
      expect(d.canMarkArrived, isFalse);
      expect(d.releaseGivesStrike(now: DateTime.utc(2026, 12, 20, 15)), isFalse);
      expect(d.releaseGivesStrike(now: DateTime.utc(2026, 12, 20, 17)), isTrue);

      final open = OpenDelivery.tryParse({
        'order_id': 32,
        'actions': [_action('choose', available: false, code: 'ratings_pending', text: 'Rate first.')],
      })!;
      expect(open.actions!['choose']!.waitsForRatings, isTrue);
    });
  });

  test('a history entry of another type is not a status change', () {
    final steps = OrderHistoryStep.listFrom([
      {'type': 'status', 'status': 'accepted', 'by': 'farmer', 'at': '2026-12-19T08:05:00Z'},
      {'type': 'switched_to_buyer_pickup', 'status': 'accepted', 'by': 'buyer', 'at': '2026-12-20T08:05:00Z'},
    ]);
    expect(steps.first.label, 'Accepted');
    expect(steps.last.isStatusChange, isFalse);
    expect(steps.last.label, 'Switched to buyer pickup');
    expect(OrderHistoryStep.withMover(steps, 'Juan Haulers')[1].status, 'chosen');
  });

  test('a Violation with its next step and review', () {
    final standing = BuyerStanding.fromJson({
      'count': 1,
      'strikes': [
        {
          'strike_id': 4, 'order_id': 140, 'reason': 'late_payment', 'reason_label': 'Late', 'note': '',
          'next_step': 'Pay within 24 hours.', 'created_at': '2026-12-19T02:05:00Z', 'removed': false,
          'review': null, 'can_ask_review': true, 'review_until': '2027-01-18T02:05:00Z',
        },
        {
          'strike_id': 3, 'order_id': null, 'reason': 'late_withdrawal', 'reason_label': 'Late', 'removed': true,
          'review': {'state': 'removed', 'reason': 'I was sick', 'reply': 'Accepted.'}, 'can_ask_review': false,
        },
      ],
      'unpaid_blocks': [
        {'order_id': 152, 'crop_name': 'Tomato', 'next_step': 'Contact Farm to Home to settle it.'},
      ],
    });
    expect(standing.activeCount, 1);
    expect(standing.strikes.first.canAskReview, isTrue);
    expect(standing.strikes.first.nextStep, 'Pay within 24 hours.');
    expect(standing.strikes.last.review!.reply, 'Accepted.');
    expect(standing.unpaidBlocks.single.nextStep, 'Contact Farm to Home to settle it.');
    expect(AccountStrike.tryParse({'reason': 'x'}), isNull);
  });

  test('the listing list carries the crop calendar and who delivers', () {
    final l = FarmerListingModel.fromJson({
      'listing_id': 5,
      'title': 'Tomato',
      'price_per_kg': 40,
      'available_stock_kg': 0,
      'is_active': true,
      'farmer_delivers': true,
      'calendar': {
        'calendar_id': 20,
        'planting_start': '2026-10-01',
        'harvesting_start': '2027-01-10',
        'harvesting_end': '2027-01-20',
        'expected_quantity_kg': '500.00',
      },
    });
    expect(l.calendar!.expectedQuantityKg, 500);
    expect(l.calendar!.setsUpPreorders, isTrue);
    expect(l.copyWith(pricePerKg: 45).calendar, same(l.calendar));
    expect(l.farmerDelivers, isTrue);
    expect(l.copyWith(farmerDelivers: false).farmerDelivers, isFalse);
    expect(FarmerListingModel.fromJson({'listing_id': 6}).calendar, isNull);
  });

  test('the farmer profile route', () {
    final p = FarmerPublicProfile.fromJson('9', {
      'farmer_id': 9,
      'name': 'Ana Dela Cruz',
      'verified': true,
      'farms': [
        {'farm_name': 'Dela Cruz Farm', 'barangay': 'Sto. Rosario', 'municipality_city': 'Angeles City', 'province': 'Pampanga'},
      ],
      'farmer_rating': null,
      'listings': [],
    });
    expect(p.name, 'Ana Dela Cruz');
    expect(p.isVerified, isTrue);
    expect(p.farms.single.name, 'Dela Cruz Farm');
    expect(p.location, contains('Angeles City'));
    expect(p.rating, isNull);
  });

  test('login refusals are read by code', () {
    LoginResult refused(String code) =>
        LoginResult(success: false, statusCode: 403, errorMessage: '', serverDetail: 'Changed words.', serverCode: code);
    expect(refused('verification_required').needsVerification, isTrue);
    expect(refused('wrong_role_login').isNotFarmerAccount, isTrue);
    expect(refused('cannot_log_in_here').cannotLogInHere, isTrue);
    expect(refused('').needsVerification, isFalse);
  });

  test('new notifications open the right page', () {
    NotificationModel n(String kind, Map<String, dynamic> data) => NotificationModel.fromServer(
        {'notification_id': 1, 'kind': kind, 'title': 't', 'body': 'b', 'data': data, 'created_at': null, 'read_at': null})!;
    final strike = n('strike.reviewed', {'strike_id': 4, 'order_id': 12});
    expect(strike.opensStrikes, isTrue);
    expect(strike.opensOrders, isFalse);
    expect(n('crop_type.approved', {'crop_type_id': 3}).opensCropRequests, isTrue);
    final toFarmer = n('preorder.short', {'crop_id': 1, 'order_ids': [2, 3]});
    expect(toFarmer.opensOrders, isTrue);
    expect(toFarmer.senderRole, isNull);
    expect(n('preorder.short', {'order_id': 2, 'version': 3}).senderRole, 'Farmer');
  });
}
