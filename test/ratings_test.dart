import 'dart:convert';

import 'package:farmm/screens/ratings/rate_orders_screen.dart';
import 'package:farmm/services/ratings_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _dueOrder = {
  'order_id': 12,
  'crop_name': 'Tomato',
  'quantity_kg': 10.0,
  'completed_at': '2026-12-20T01:00:00Z',
  'rate_by': '2026-12-27',
  'due_since': '2026-12-23',
  'open': true,
  'people': [
    {'rated': 'farmer', 'name': 'Ana Dela Cruz of Dela Cruz Farm', 'rating': null, 'can_answer': true},
    {
      'rated': 'mover',
      'name': 'Haul Co',
      'rating': {
        'rating_id': 5,
        'order_id': 12,
        'rated': 'mover',
        'stars': 4,
        'no_opinion': false,
        'comment': 'On time',
        'comment_state': 'pending',
        'revealed': false,
        'can_change': true,
      },
      'can_answer': true,
    },
  ],
};

void main() {
  test('an Order with Ratings Due is read as the guide shows it', () {
    final o = OrderToRate.tryParse(_dueOrder)!;
    expect(o.orderId, 12);
    expect(o.rateBy, DateTime(2026, 12, 27));
    expect(o.dueSince, DateTime(2026, 12, 23));
    expect(o.people.length, 2);
    expect(o.waiting.map((p) => p.rated), ['farmer']);
    expect(o.people[1].rating!.stars, 4);
    expect(o.people[1].rating!.commentState, 'pending');
  });

  test('a rating summary has an average only from 3 Ratings', () {
    final s = RatingSummary.tryParse({
      'average': 4.3,
      'count': 7,
      'comments': [
        {'comment': 'Always on time', 'from': 'a Buyer', 'stars': 5, 'at': '2026-12-22T04:00:00Z'},
      ],
    })!;
    expect(s.average, 4.3);
    expect(s.comments.single.from, 'a Buyer');
    expect(RatingSummary.tryParse(null), isNull);
  });

  test('a 403 ratings_pending answer opens the rating screen with its Orders', () {
    RatingsDue.reset();
    final body = jsonEncode({
      'code': 'ratings_pending',
      'detail': 'Rate the people on your Completed Orders first, or skip them.',
      'count': 1,
      'orders': [_dueOrder],
    });
    expect(RatingsDue.isRatingsPending(body), isTrue);
    expect(RatingsDue.isRatingsPending('{"detail": "Forbidden"}'), isFalse);
    RatingsDue.blocked(body);
    expect(RatingsDue.show.value!.single.orderId, 12);
    RatingsDue.reset();
    expect(RatingsDue.show.value, isNull);
  });

  testWidgets('Ratings Due screen: stars, No opinion, and a skip asks first', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: RateOrdersScreen(orders: [OrderToRate.tryParse(_dueOrder)!], due: true),
    ));
    expect(find.text('Order #12 · 10 kg Tomato'), findsOneWidget);
    expect(find.text('No opinion'), findsNWidgets(2));
    expect(find.text('Skip all 1 Order'), findsOneWidget);

    await tester.tap(find.text('Skip this Order'));
    await tester.pumpAndSettle();
    expect(find.text('Skip Order #12?'), findsOneWidget);
    expect(find.text('A skip is final. You can\'t rate Order #12 later.'), findsOneWidget);
    // Rate now and Skip are the same kind of button.
    expect(find.widgetWithText(OutlinedButton, 'Rate now'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Skip'), findsOneWidget);
    await tester.tap(find.text('Rate now'));
    await tester.pumpAndSettle();
    expect(find.text('Skip Order #12?'), findsNothing);
  });
}
