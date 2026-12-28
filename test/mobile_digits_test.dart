import 'package:farmm/widgets/signup_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<TextEditingController> field(WidgetTester tester) async {
    final c = TextEditingController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TextField(controller: c, inputFormatters: SignUpStyle.mobileDigits)),
    ));
    return c;
  }

  testWidgets('a mobile number field takes 09 and 9 more digits only', (tester) async {
    final c = await field(tester);
    await tester.enterText(find.byType(TextField), '091234567891234');
    expect(c.text, '09123456789');
    await tester.enterText(find.byType(TextField), '0917-123 4567');
    expect(c.text, '09171234567');
  });

  testWidgets('+63 and 9xx numbers become 09xx; other starts are refused', (tester) async {
    final c = await field(tester);
    await tester.enterText(find.byType(TextField), '+63 917 123 4567');
    expect(c.text, '09171234567');
    await tester.enterText(find.byType(TextField), '');
    await tester.enterText(find.byType(TextField), '9171234567');
    expect(c.text, '09171234567');
    await tester.enterText(find.byType(TextField), '');
    await tester.enterText(find.byType(TextField), '08171234567');
    expect(c.text, '');
  });

  test('the one rule: 09 + 9 digits', () {
    expect(SignUpStyle.checkMobile('09171234567'), isNull);
    expect(SignUpStyle.checkMobile('0917123456'), SignUpStyle.mobileError);
    expect(SignUpStyle.checkMobile('08171234567'), SignUpStyle.mobileError);
    expect(SignUpStyle.localMobile('+639171234567'), '09171234567');
  });
}
