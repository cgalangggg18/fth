import 'package:farmm/models/farmer_listing_model.dart';
import 'package:farmm/models/farmer_order_model.dart';
import 'package:farmm/screens/farmer_dashboard/crop_info.dart';
import 'package:farmm/widgets/drop_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a crop shows only its own orders', () {
    final listing = FarmerListingModel.fromJson({'listing_id': 90, 'crop_id': 7, 'title': 'Eggplant'});
    FarmerOrderModel order(int id, int cropId) =>
        FarmerOrderModel.fromJson({'order_id': id, 'version': 3, 'status': 'proposed', 'crop_id': cropId});
    final mine = ordersForListing([order(1, 7), order(2, 8), order(3, 7)], listing);
    expect(mine.map((o) => o.orderId), ['1', '3']);
  });

  testWidgets('a section shows its summary closed and its content open', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: DropSection(icon: Icons.eco, title: 'Orders', summary: '2 orders', child: Text('Order #1')),
      ),
    ));
    expect(find.text('2 orders'), findsOneWidget);
    expect(find.text('Order #1'), findsNothing);

    await tester.tap(find.text('Orders'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Order #1'), findsOneWidget);
    expect(find.text('2 orders'), findsNothing);
  });

  testWidgets('in a group, opening a section closes the other one', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: DropGroup(
          initiallyOpen: 'Crop details',
          child: Column(
            children: [
              DropSection(icon: Icons.eco, title: 'Crop details', child: Text('70 kg')),
              DropSection(icon: Icons.shopping_bag, title: 'Orders', child: Text('Order #1')),
            ],
          ),
        ),
      ),
    ));
    expect(find.text('70 kg'), findsOneWidget);
    expect(find.text('Order #1'), findsNothing);

    await tester.tap(find.text('Orders'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('70 kg'), findsNothing);
    expect(find.text('Order #1'), findsOneWidget);

    // Tapping the open one closes it.
    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    expect(find.text('Order #1'), findsNothing);
  });

  testWidgets('a dropdown card toggles on a tap, but not on its buttons', (tester) async {
    var toggles = 0, presses = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DropCard(
          open: true,
          onToggle: () => toggles++,
          child: Column(children: [
            const Text('Order #1'),
            TextButton(onPressed: () => presses++, child: const Text('Pay')),
          ]),
        ),
      ),
    ));
    await tester.tap(find.text('Pay'));
    expect((toggles, presses), (0, 1));
    await tester.tap(find.text('Order #1'));
    expect((toggles, presses), (1, 1));
  });
}
