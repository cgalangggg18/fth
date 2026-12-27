import 'package:farmm/utils/crop_today.dart';
import 'package:farmm/widgets/crop_month_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a harvest is filled from its first until its last day', (tester) async {
    DateTime? turnedTo;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CropMonthCalendar(
            month: DateTime(2027, 1),
            spans: [(work: CropWork.harvest, start: DateTime(2027, 1, 15), end: DateTime(2027, 2, 14))],
            onMonth: (m) => turnedTo = m,
          ),
        ),
      ),
    ));
    expect(find.text('January 2027'), findsOneWidget);
    Color? numberColor(String day) => tester.widget<Text>(find.text(day)).style?.color;
    expect(numberColor('15'), Colors.white); // the first day's dark circle
    expect(numberColor('16'), isNot(Colors.white));
    final bands = tester.widgetList<ColoredBox>(find.byType(ColoredBox)).where((b) => b.color == CropWork.harvest.band);
    // Half of the 15th, then both halves of the 16th to the 31st.
    expect(bands.length, 1 + 16 * 2);
    await tester.tap(find.byIcon(Icons.chevron_right));
    expect(turnedTo, DateTime(2027, 2));
  });

  testWidgets('days that can\'t be picked are faded', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CropMonthCalendar(
            month: DateTime(2027, 5),
            spans: const [],
            onMonth: (_) {},
            firstDay: DateTime(2027, 5, 10),
          ),
        ),
      ),
    ));
    expect(tester.widget<Text>(find.text('9')).style?.color, Colors.black26);
    expect(tester.widget<Text>(find.text('10')).style?.color, isNot(Colors.black26));
  });

  testWidgets('the dates say from what day until what day', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SpanDates(start: DateTime(2027, 1, 15), end: DateTime(2027, 2, 14)))));
    for (final text in ['Jan 15', 'until', 'Feb 14', '31 days']) {
      expect(find.text(text), findsOneWidget);
    }
  });
}
