// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:farmm/main.dart';
import 'package:farmm/providers/locale_provider.dart';
import 'package:farmm/providers/user_provider.dart';
import 'package:farmm/providers/farmer_registration_provider.dart';
import 'package:farmm/providers/logistics_registration_provider.dart';
import 'package:farmm/providers/bulk_buyer_registration_provider.dart';
import 'package:farmm/providers/settings_provider.dart';

void main() {
  testWidgets('App loads smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LocaleProvider()),
          ChangeNotifierProvider(create: (_) => UserProvider()),
          ChangeNotifierProvider(create: (_) => FarmerRegistrationProvider()),
          ChangeNotifierProvider(create: (_) => LogisticsRegistrationProvider()),
          ChangeNotifierProvider(create: (_) => BulkBuyerRegistrationProvider()),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
        ],
        child: const AgriGrowApp(),
      ),
    );

    expect(find.byType(AgriGrowApp), findsOneWidget);
  });
}
