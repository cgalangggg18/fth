import 'package:farmm/widgets/more_info.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('details show only after tapping the short line', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: MoreInfo(summary: 'When is a Violation added?', details: ['Withdrawing late adds a Violation.']),
      ),
    ));
    expect(find.text('When is a Violation added?'), findsOneWidget);
    expect(find.text('Withdrawing late adds a Violation.'), findsNothing);

    await tester.tap(find.text('When is a Violation added?'));
    await tester.pumpAndSettle();
    expect(find.text('Withdrawing late adds a Violation.'), findsOneWidget);

    await tester.tap(find.text('When is a Violation added?'));
    await tester.pumpAndSettle();
    expect(find.text('Withdrawing late adds a Violation.'), findsNothing);
  });
}
