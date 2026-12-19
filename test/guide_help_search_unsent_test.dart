import 'package:farmm/services/auth_service.dart';
import 'package:farmm/services/unsent_messages.dart';
import 'package:farmm/widgets/help_sheet.dart';
import 'package:farmm/widgets/order_search_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.currentUserData = {'user_id': 5};
  });

  group('Order search', () {
    test('every word must appear, in any field, any case', () {
      expect(matchesAllWords('corn maria', ['Order #12', 'Corn', 'Maria Market']), isTrue);
      expect(matchesAllWords('#12', ['Order #12']), isTrue);
      expect(matchesAllWords('corn juan', ['Corn', 'Maria']), isFalse);
      expect(matchesAllWords('  ', ['anything']), isTrue);
      expect(matchesAllWords('rice', [null, 'Rice']), isTrue);
    });

    test('date range counts whole days', () {
      final range = DateTimeRange(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 3));
      expect(inDateRange(DateTime(2026, 12, 3, 23, 59), range), isTrue);
      expect(inDateRange(DateTime(2026, 12, 1), range), isTrue);
      expect(inDateRange(DateTime(2026, 12, 4), range), isFalse);
      expect(inDateRange(null, range), isFalse);
      expect(inDateRange(null, null), isTrue);
    });

    testWidgets('shows the chosen days and clears them', (tester) async {
      DateTimeRange? dates = DateTimeRange(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 19));
      final controller = TextEditingController();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => OrderSearchBar(
              controller: controller,
              hint: 'Search crop, buyer or order #',
              accent: Colors.green,
              onChanged: (_) {},
              dates: dates,
              onDatesChanged: (r) => setState(() => dates = r),
            ),
          ),
        ),
      ));
      expect(find.text('Placed: Dec 1 to Dec 19'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(dates, isNull);
      expect(find.text('Placed: Dec 1 to Dec 19'), findsNothing);
    });
  });

  group('Unsent chat messages', () {
    test('failed text and the draft are kept per account and chat', () async {
      await UnsentMessages.saveFailed('5', 9, ['Hello po', '  ']);
      await UnsentMessages.saveDraft('5', 9, 'Kailan po');
      expect(await UnsentMessages.failed('5', 9), ['Hello po']);
      expect(await UnsentMessages.draft('5', 9), 'Kailan po');
      expect(await UnsentMessages.failed('5', 10), isEmpty);
      expect(await UnsentMessages.failed('6', 9), isEmpty);
    });

    test('sending everything removes them; logout forgets all', () async {
      await UnsentMessages.saveFailed('5', 9, ['Hello po']);
      await UnsentMessages.saveFailed('5', 9, []);
      expect(await UnsentMessages.failed('5', 9), isEmpty);

      await UnsentMessages.saveFailed('5', 9, ['Hello po']);
      await UnsentMessages.saveDraft('5', 9, 'Kailan po');
      await UnsentMessages.clear();
      expect(await UnsentMessages.failed('5', 9), isEmpty);
      expect(await UnsentMessages.draft('5', 9), '');
    });

    test('nothing is kept when the account is unknown', () async {
      await UnsentMessages.saveFailed(null, 9, ['Hello']);
      expect(await UnsentMessages.failed(null, 9), isEmpty);
    });
  });

  group('First-time guide', () {
    testWidgets('shows once per account, Skip closes it', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
        ctx = c;
        return const Scaffold();
      })));

      FirstTimeGuide.showIfNew(ctx, GuideRole.farmer);
      await tester.pumpAndSettle();
      expect(find.text('Welcome to AniHatid'), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to AniHatid'), findsNothing);

      FirstTimeGuide.showIfNew(ctx, GuideRole.farmer);
      await tester.pumpAndSettle();
      expect(find.text('Welcome to AniHatid'), findsNothing);

      // Another role on the same account still gets its own guide.
      FirstTimeGuide.showIfNew(ctx, GuideRole.buyer);
      await tester.pumpAndSettle();
      expect(find.text('Welcome to AniHatid'), findsOneWidget);
    });

    testWidgets('Next goes through every card to the last button', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
        ctx = c;
        return const Scaffold();
      })));
      FirstTimeGuide.show(ctx, GuideRole.logistics);
      await tester.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Start using AniHatid'), findsOneWidget);
      await tester.tap(find.text('Start using AniHatid'));
      await tester.pumpAndSettle();
      expect(find.text('Start using AniHatid'), findsNothing);
    });
  });

  group('Help screen', () {
    test('every role has its own questions', () {
      for (final role in GuideRole.values) {
        expect(helpQuestions[role], isNotEmpty);
      }
    });

    testWidgets('opens a question and replays the guide', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HelpCenterScreen(role: GuideRole.buyer)));
      expect(find.text('How do I pay?'), findsOneWidget);
      await tester.tap(find.text('How do I pay?'));
      await tester.pumpAndSettle();
      expect(find.text('Pay within 24 hours of arrival to avoid a Strike.'), findsOneWidget);

      await tester.tap(find.text('Show the first-time guide again'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to AniHatid'), findsOneWidget);
    });
  });
}
