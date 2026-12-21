import 'package:farmm/utils/age_validator.dart';
import 'package:farmm/widgets/birthdate_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DateTime? result;

  Future<void> open(WidgetTester tester, {String? current}) async {
    result = null;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      return Scaffold(
        body: TextButton(
          onPressed: () async => result = await showBirthdatePicker(context, current: current, accent: Colors.green),
          child: const Text('open'),
        ),
      );
    })));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('starts on the saved birthday and OK keeps it', (tester) async {
    await open(tester, current: '1979-06-15');
    expect(find.text('Date of birth'), findsOneWidget);
    expect(find.textContaining('June 15, 1979'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(result, DateTime(1979, 6, 15));
  });

  testWidgets('with no birthday yet, OK gives an adult birthday', (tester) async {
    await open(tester);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(AgeValidator.isAdult(result!), isTrue);
  });

  testWidgets('Cancel gives nothing', (tester) async {
    await open(tester, current: '1990-01-01');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  test('birth years go back 100 years, no further', () {
    final now = DateTime.now();
    expect(AgeValidator.earliestBirthDate, DateTime(now.year - 100, 1, 1));
    expect(AgeValidator.validate('1900-01-01'), isNotNull);
    expect(AgeValidator.validate('${now.year - 99}-06-15'), isNull);
  });
}
