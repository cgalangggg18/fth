import 'package:farmm/screens/farmer_dashboard/form_back_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _openSheet(WidgetTester tester, {required bool changed}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            enableDrag: false,
            builder: (_) => FormBackGuard(
              isSheet: true,
              hasChanges: () => changed,
              child: SizedBox(
                height: 400,
                child: ListView(children: [
                  const Text('ADD EXPENSES'),
                  for (var i = 0; i < 40; i++) SizedBox(height: 40, child: Text('Row $i')),
                ]),
              ),
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('pulling an unchanged sheet down closes it', (tester) async {
    await _openSheet(tester, changed: false);
    await tester.drag(find.text('ADD EXPENSES'), const Offset(0, 150));
    await tester.pumpAndSettle();
    expect(find.text('ADD EXPENSES'), findsNothing);
  });

  testWidgets('with unsaved input it asks first', (tester) async {
    await _openSheet(tester, changed: true);
    await tester.drag(find.text('ADD EXPENSES'), const Offset(0, 150));
    await tester.pumpAndSettle();
    expect(find.text('Discard your changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('ADD EXPENSES'), findsOneWidget);
  });

  testWidgets('scrolling back up does not close it', (tester) async {
    await _openSheet(tester, changed: false);
    await tester.drag(find.text('Row 5'), const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Row 7'), const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(find.text('Row 7'), findsOneWidget);
  });
}
