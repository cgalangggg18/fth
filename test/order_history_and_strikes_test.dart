import 'package:farmm/models/buyer_order.dart';
import 'package:farmm/services/buyer_order_service.dart';
import 'package:farmm/utils/server_words.dart';
import 'package:farmm/models/farmer_order_model.dart';
import 'package:farmm/models/order_history.dart';
import 'package:farmm/services/logistics_service.dart';
import 'package:flutter_test/flutter_test.dart';

// `history` of the v3 order object and the Mover's strikes/ (API_GUIDE.md).
void main() {
  final history = [
    {'status': 'proposed', 'by': 'buyer', 'at': '2026-12-15T02:00:00Z', 'note': null},
    {'status': 'accepted', 'by': 'farmer', 'at': '2026-12-15T03:10:00Z', 'note': ''},
    {'status': 'withdrawn', 'by': 'buyer', 'at': '2026-12-16T01:00:00Z', 'note': 'Changed plans'},
    {'by': 'buyer'}, // no status: skipped
  ];

  test('history is read oldest first with who and when', () {
    final steps = OrderHistoryStep.listFrom(history);
    expect(steps.map((s) => s.status), ['proposed', 'accepted', 'withdrawn']);
    expect(steps[1].label, 'Accepted');
    expect(steps[1].byLabel, 'by the farmer');
    expect(steps[1].note, isNull);
    expect(steps[2].isStop, isTrue);
    expect(steps[2].note, 'Changed plans');
    expect(steps[0].at, isNotNull);
    expect(OrderHistoryStep.listFrom(null), isEmpty);
  });

  test('both order models keep the history', () {
    final json = {'order_id': 140, 'version': 3, 'status': 'withdrawn', 'history': history};
    expect(BuyerOrder.fromJson(Map<String, dynamic>.from(json)).history, hasLength(3));
    expect(FarmerOrderModel.fromJson(Map<String, dynamic>.from(json)).history, hasLength(3));
  });

  test('a Mover strike', () {
    final s = MoverStrike.tryParse({
      'strike_id': 4,
      'order_id': 140,
      'reason': 'no_show',
      'reason_label': 'Did not show up at the Farm',
      'note': 'Never came',
      'created_at': '2026-12-16T01:00:00Z',
    })!;
    expect(s.orderId, 140);
    expect(s.reasonLabel, 'Did not show up at the Farm');
    expect(MoverStrike.tryParse({'reason': 'late_release', 'strike_id': 5})!.reasonLabel,
        'Gave a delivery back less than 24 hours before pickup');
    expect(MoverStrike.tryParse({'reason': 'x'}), isNull);
  });

  test('the delivery company shows right after Accepted', () {
    final steps = OrderHistoryStep.listFrom([
      {'status': 'proposed', 'by': 'buyer', 'at': '2026-12-19T07:57:00Z'},
      {'status': 'accepted', 'by': 'farmer', 'at': '2026-12-19T08:05:00Z'},
    ]);
    final shown = OrderHistoryStep.withMover(steps, 'Juan Haulers');
    expect(shown.map((s) => s.status), ['proposed', 'accepted', 'chosen']);
    expect(shown.last.note, 'Juan Haulers');
    expect(shown.last.at, isNull);
    expect(OrderHistoryStep.withMover(steps, null), steps);
  });

  test("the server's \"Strike\" is shown as \"Violation\"", () {
    expect(inAppWords('Strike removed after review'), 'Violation removed after review');
    expect(BuyerOrderService.serverMessage({'detail': 'Strike not found.'}, 404), 'Violation not found.');
  });
}
