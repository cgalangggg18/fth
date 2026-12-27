import 'package:farmm/localization/app_localizations.dart';
import 'package:farmm/localization/crop_names.dart';
import 'package:farmm/widgets/crop_type_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('crop names follow the language', () {
    expect(cropNameIn('Eggplant', 'fil'), 'Talong');
    expect(cropNameIn('Eggplant', 'en'), 'Eggplant');
    expect(cropNameIn('tomato', 'fil'), 'Kamatis');
    expect(cropNameIn('🍆 Eggplant', 'fil'), '🍆 Talong');
    expect(cropNameIn('Eggplant (Long purple)', 'fil'), 'Talong (Long purple)');
    expect(cropNameIn('Squash – Grade A', 'fil'), 'Kalabasa – Grade A');
  });

  test('what the farmer typed stays as typed', () {
    expect(cropNameIn('Fresh native eggplant', 'fil'), 'Fresh native eggplant');
    expect(cropNameIn('Okra', 'fil'), 'Okra');
    expect(cropNameIn('', 'fil'), '');
  });

  testWidgets('the crop list shows and finds Filipino names, and returns the English one', (tester) async {
    String? picked;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('fil'),
      supportedLocales: const [Locale('en'), Locale('fil')],
      localizationsDelegates: const [
        AppLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await showCropTypePicker(
              context,
              types: const ['Eggplant', 'Tomato', 'Squash'],
              otherValue: 'other',
              accent: Colors.green,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Talong'), findsOneWidget);
    expect(find.text('Kamatis'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'talong');
    await tester.pumpAndSettle();
    expect(find.text('Kamatis'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, 'Talong'));
    await tester.pumpAndSettle();
    expect(picked, 'Eggplant');
  });
}
