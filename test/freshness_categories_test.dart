import 'package:farmm/models/freshness.dart';
import 'package:farmm/services/crop_service.dart';
import 'package:farmm/widgets/crop_type_picker.dart';
import 'package:farmm/widgets/freshness_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Freshness reads good_until and ignores best_before', () {
    final f = Freshness.tryParse({
      'harvested_at': '2026-12-20T07:30:00+08:00',
      'good_until': '2026-12-26',
      'best_before': '2026-12-27',
      'days_left': 7,
      'level': 'fresh',
    })!;
    expect(f.goodUntil, DateTime(2026, 12, 26));
    expect(f.daysLeft, 7);
    expect(f.isPast, isFalse);
    expect(Freshness.tryParse(null), isNull);
  });

  test('ETA: the same day as pickup, or a clock time once picked up', () {
    final accepted = ServerEta.tryParse({'estimate': true, 'arrives_on': '2026-12-23', 'arrives_at': null, 'travel_minutes': 45})!;
    expect(accepted.arrivesOn, DateTime(2026, 12, 23));
    expect(accepted.arrivesAt, isNull);
    expect(ServerEta.tryParse(null), isNull);
  });

  test('a Reference Price keeps its source and age', () {
    final p = ReferencePrice.tryParse({
      'low': '40.00', 'high': '55.00', 'market': 'Balintawak Market, Quezon City',
      'observed_on': '2026-12-18', 'source': 'DA Bantay Presyo', 'is_old': false,
    })!;
    expect(p.low, 40);
    expect(p.high, 55);
    expect(p.source, 'DA Bantay Presyo');
    expect(ReferencePrice.tryParse(null), isNull);
  });

  testWidgets('the freshness chip says it is an estimate', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          FreshnessChip(freshness: Freshness(goodUntil: DateTime(2026, 12, 24), daysLeft: 3, level: 'fresh')),
          const ReferencePriceNote(price: ReferencePrice(low: 40, high: 55, source: 'DA Bantay Presyo')),
        ]),
      ),
    ));
    expect(find.text('Good until Thu, Dec 24 · estimate'), findsOneWidget);
    expect(find.text('A reference, not a set price.'), findsOneWidget);
  });
}
