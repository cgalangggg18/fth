import 'package:farmm/providers/locale_provider.dart';
import 'package:farmm/providers/settings_provider.dart';
import 'package:farmm/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the font size slides like a volume control', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider(create: (_) => LocaleProvider()),
      ],
      child: const MaterialApp(home: SettingsScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(Slider));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(Slider), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(settings.fontSizeOption, FontSizeOption.extraLarge);

    await tester.tap(find.byTooltip('Smaller text'));
    await tester.pumpAndSettle();
    expect(settings.fontSizeOption, FontSizeOption.large);
    expect(find.text('Large (115%)'), findsOneWidget);
  });
}
