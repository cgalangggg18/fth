// Smoke test: the app starts and shows its first screen.

import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:farmm/main.dart';
import 'package:farmm/providers/locale_provider.dart';
import 'package:farmm/providers/user_provider.dart';
import 'package:farmm/providers/farmer_registration_provider.dart';
import 'package:farmm/providers/logistics_registration_provider.dart';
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
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
        ],
        child: const AgriGrowApp(),
      ),
    );

    expect(find.byType(AgriGrowApp), findsOneWidget);
  });
}
