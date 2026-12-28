import 'package:farmm/widgets/crop_type_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String? picked;

  Future<void> open(WidgetTester tester) async {
    picked = null;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await showCropTypePicker(
              context,
              types: [for (var i = 0; i < 100; i++) 'Crop $i'],
              otherValue: 'other',
              accent: Colors.green,
              onProposed: () {},
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('adding a crop is in view without scrolling', (tester) async {
    await open(tester);
    expect(find.text('Type my crop'), findsNothing);
    await tester.tap(find.text("Can't find your crop?"));
    await tester.pumpAndSettle();
    expect(find.text('Request a new crop'), findsOneWidget);
    await tester.tap(find.text('Type my crop'));
    await tester.pumpAndSettle();
    expect(picked, 'other');
  });

  testWidgets('a search with no result shows both choices', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Type my crop'), findsOneWidget);
    expect(find.text('Request a new crop'), findsOneWidget);
    expect(find.text("Can't find your crop?"), findsNothing);
  });
}
