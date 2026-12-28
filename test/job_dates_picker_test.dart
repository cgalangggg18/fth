import 'package:farmm/screens/farmer_dashboard/job_dates_picker.dart';
import 'package:farmm/utils/crop_today.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Opens the picker, taps [days], then "Use these dates".
  Future<DateTimeRange?> pick(
    WidgetTester tester,
    List<String> days, {
    DateTime? start,
    DateTime? end,
    bool editEnd = false,
  }) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    DateTimeRange? result;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showJobDatesPicker(
              context,
              work: CropWork.landPreparation,
              firstDate: DateTime(2027, 5, 3),
              lastDate: DateTime(2028),
              start: start,
              end: end,
              editEnd: editEnd,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    for (final day in days) {
      await tester.tap(find.text(day));
      await tester.pump();
    }
    await tester.tap(find.text('Use these dates'));
    await tester.pumpAndSettle();
    return result;
  }

  DateTimeRange may(int a, int b) => DateTimeRange(start: DateTime(2027, 5, a), end: DateTime(2027, 5, b));

  testWidgets('the first tap stays when the last day is tapped', (tester) async {
    expect(await pick(tester, ['20', '27']), may(20, 27));
  });

  testWidgets('tapping backwards keeps both days', (tester) async {
    expect(await pick(tester, ['27', '20']), may(20, 27));
  });

  testWidgets('one tap is a one-day job', (tester) async {
    expect(await pick(tester, ['20']), may(20, 20));
  });

  testWidgets('from the end box, only the last day changes', (tester) async {
    expect(await pick(tester, ['25'], start: DateTime(2027, 5, 10), end: DateTime(2027, 5, 12), editEnd: true), may(10, 25));
  });

  testWidgets('a day that is too early is refused', (tester) async {
    expect(await pick(tester, ['20', '1', '27']), may(20, 27));
  });
}
