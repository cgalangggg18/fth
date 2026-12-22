import 'package:farmm/widgets/more_info.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('details show only after tapping the short line', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: MoreInfo(summary: 'When is a Strike added?', details: ['Withdrawing late adds a Strike.']),
      ),
    ));
    expect(find.text('When is a Strike added?'), findsOneWidget);
    expect(find.text('Withdrawing late adds a Strike.'), findsNothing);

    await tester.tap(find.text('When is a Strike added?'));
    await tester.pumpAndSettle();
    expect(find.text('Withdrawing late adds a Strike.'), findsOneWidget);

    await tester.tap(find.text('When is a Strike added?'));
    await tester.pumpAndSettle();
    expect(find.text('Withdrawing late adds a Strike.'), findsNothing);
  });
}
