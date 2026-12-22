import 'dart:io' show SocketException;
import 'package:farmm/services/auth_service.dart';
import 'package:farmm/services/offline_cache.dart';
import 'package:farmm/widgets/needs_attention.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Weak-signal mode', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      AuthService.currentUserData = {'user_id': 7};
      OfflineStatus.showingSavedFrom.value = null;
    });

    test('saves lists, never photos, uploads or payments', () {
      expect(OfflineCache.isSaved(Uri.parse('https://x.test/api/businesses/orders/')), isTrue);
      expect(OfflineCache.isSaved(Uri.parse('https://x.test/api/movers/deliveries/open/')), isTrue);
      expect(OfflineCache.isSaved(Uri.parse('https://x.test/api/movers/orders/3/arrival-photo/')), isFalse);
      expect(OfflineCache.isSaved(Uri.parse('https://x.test/api/businesses/orders/3/pay/')), isFalse);
      expect(OfflineCache.isSaved(Uri.parse('https://x.test/api/auth/login/')), isFalse);
    });

    test('shows the saved list when the internet drops, then clears when back', () async {
      final url = Uri.parse('https://x.test/api/businesses/orders/');
      var online = true;
      final client = OfflineCachingClient(MockClient((request) async {
        if (!online) throw const SocketException('no signal');
        return http.Response('[{"id":12}]', 200, headers: {'content-type': 'application/json'});
      }));

      expect((await client.get(url)).body, '[{"id":12}]');
      await Future<void>.delayed(const Duration(milliseconds: 20)); // let the save finish
      expect(OfflineStatus.showingSavedFrom.value, isNull);

      online = false;
      final saved = await client.get(url);
      expect(saved.statusCode, 200);
      expect(saved.body, '[{"id":12}]');
      expect(saved.headers['x-anihatid-saved-at'], isNotNull);
      expect(OfflineStatus.showingSavedFrom.value, isNotNull);

      online = true;
      await client.get(url);
      expect(OfflineStatus.showingSavedFrom.value, isNull);
    });

    test('nothing saved: the error still shows; logout forgets the lists', () async {
      final url = Uri.parse('https://x.test/api/farmers/listings/');
      final down = OfflineCachingClient(MockClient((_) async => throw const SocketException('no signal')));
      await expectLater(down.get(url), throwsA(isA<SocketException>()));

      await OfflineCache.save(url, '[]'.codeUnits, 'application/json');
      expect(await OfflineCache.load(url), isNotNull);
      await OfflineCache.clear();
      expect(await OfflineCache.load(url), isNull);
    });

    test('another account never sees the saved lists', () async {
      final url = Uri.parse('https://x.test/api/businesses/orders/');
      await OfflineCache.save(url, '[1]'.codeUnits, 'application/json');
      AuthService.currentUserData = {'user_id': 8};
      expect(await OfflineCache.load(url), isNull);
    });

    test('sending something is never answered from the saved copy', () async {
      final url = Uri.parse('https://x.test/api/businesses/orders/');
      await OfflineCache.save(url, '[1]'.codeUnits, 'application/json');
      final down = OfflineCachingClient(MockClient((_) async => throw const SocketException('no signal')));
      await expectLater(down.post(url, body: '{}'), throwsA(isA<SocketException>()));
    });
  });

  testWidgets('Needs attention fills in counts', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NeedsAttentionSection(
          items: [
            AttentionItem(
              key: 'unread',
              icon: Icons.chat,
              color: Colors.green,
              title: '{n} unread messages',
              values: const {'n': 3},
              subtitle: 'Buyers and delivery companies are waiting for your reply.',
              actionLabel: 'Read',
              onAction: () async {},
            ),
          ],
        ),
      ),
    ));
    expect(find.text('3 unread messages'), findsOneWidget);
    expect(find.text('Read'), findsOneWidget);
  });
}
