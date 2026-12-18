// Smoke test: the app starts and shows its first screen.

import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:farmm/main.dart';
import 'package:farmm/providers/locale_provider.dart';
import 'package:farmm/providers/user_provider.dart';
import 'package:farmm/providers/farmer_registration_provider.dart';
import 'package:farmm/providers/logistics_registration_provider.dart';
import 'package:farmm/providers/settings_provider.dart';

void main() {
  testWidgets('App loads smoke test', (WidgetTester tester) async {
    // A fresh phone: nothing saved, so no login is restored.
    SharedPreferences.setMockInitialValues({});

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

    // Let the startup splash finish (it stays at least 1.4 s and has a 5 s
    // "still loading" timer), so no timer is left running when the test ends.
    for (var i = 0; i < 7; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    expect(find.byType(AgriGrowApp), findsOneWidget);
  });
}