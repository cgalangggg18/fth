import 'package:farmm/providers/user_provider.dart' show UserRole;
import 'package:farmm/theme/app_theme.dart';
import 'package:farmm/widgets/app_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// The app is light only (dark mode was removed: harder to read for farmers).
void main() {
  test('the app theme is light', () {
    expect(AppTheme.light.brightness, Brightness.light);
    expect(AppTheme.light.scaffoldBackgroundColor, RoleTone.farmer.page);
  });

  test('each role has its own colour, on plain white surfaces', () {
    expect(AppTheme.forRole(UserRole.farmer).colorScheme.primary, AppTheme.farmerGreen);
    expect(AppTheme.forRole(UserRole.bulkBuyer).colorScheme.primary, AppTheme.buyerOrange);
    expect(AppTheme.forRole(UserRole.logistics).colorScheme.primary, AppTheme.logisticsBlue);
    expect(AppTheme.forRole(null).colorScheme.primary, AppTheme.farmerGreen);
    for (final role in UserRole.values) {
      expect(AppTheme.forRole(role).bottomSheetTheme.backgroundColor, Colors.white);
    }
  });

  testWidgets('a page header shows its title and a back arrow', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => Scaffold(appBar: pageAppBar(title: 'Payouts'))),
          ),
          child: const Text('Open'),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Payouts'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
  });
}
