import 'package:farmm/widgets/signup_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('sign-up fields have the label above the box and no icon in front', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SignUpLabeled(
          label: 'First name',
          child: TextFormField(decoration: SignUpStyle.decoration(accent: Colors.blue, hint: 'e.g. Maria')),
        ),
      ),
    ));
    expect(find.text('First name'), findsOneWidget);
    expect(find.text('e.g. Maria'), findsOneWidget);
    final label = tester.getTopLeft(find.text('First name'));
    final box = tester.getTopLeft(find.byType(TextFormField));
    expect(label.dy, lessThan(box.dy));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration!.prefixIcon, isNull);
  });

  test('labels and titles use one capital style', () {
    expect(signUpLabel('First Name'), 'First name');
    expect(signUpLabel('Business & Personal Info'), 'Business & personal info');
    expect(signUpLabel('Valid ID'), 'Valid ID');
    expect(signUpLabel('Date of birth'), 'Date of birth');
  });

  for (final role in [('Farmer', 5, Color(0xFF4CAF50)), ('Buyer', 4, Color(0xFFF57C00)), ('Logistics', 5, Color(0xFF0277BD))]) {
    testWidgets('${role.$1}: same header, step bar and title', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            appBar: signUpAppBar(context, accent: role.$3, role: role.$1, step: 2, total: role.$2, onHelp: () {}),
            body: Column(children: [
              SignUpStepBar(step: 2, total: role.$2, accent: role.$3),
              const SignUpTitle('Your account', 'You will sign in with these.'),
            ]),
          ),
        ),
      ));
      expect(find.text('Step 2 of ${role.$2} · ${role.$1} sign-up'), findsOneWidget);
      expect(find.text('Help'), findsOneWidget);
      expect(find.text('Your account'), findsOneWidget);
      final done = tester
          .widgetList<Container>(find.descendant(of: find.byType(SignUpStepBar), matching: find.byType(Container)))
          .where((c) => (c.decoration as BoxDecoration?)?.color == role.$3);
      expect(done.length, 2);
    });
  }

  testWidgets('verification page header has no step number', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          appBar: signUpAppBar(context, accent: Colors.green, role: 'Farmer', stepText: 'Verification code'),
        ),
      ),
    ));
    expect(find.text('Verification code · Farmer sign-up'), findsOneWidget);
  });
}
