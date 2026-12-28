import 'dart:async';

import 'package:farmm/services/auth_service.dart';
import 'package:farmm/services/delivery_proof.dart';
import 'package:farmm/services/offline_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final orders = Uri.parse('https://example.test/api/farmers/v3/orders/');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AuthService.currentUserData = {'user_id': 7};
    await OfflineCache.clear();
  });

  test('a slow signal shows the saved list, and keeps the late answer for the next load', () async {
    await OfflineCache.save(orders, '[1]'.codeUnits, 'application/json');
    final late = Completer<http.Response>();
    final slow = OfflineCachingClient(MockClient((_) => late.future));
    final response = await slow.get(orders);
    expect(response.body, '[1]');
    expect(OfflineStatus.showingSavedFrom.value, isNotNull);

    late.complete(http.Response('[2]', 200));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final saved = await OfflineCache.load(orders);
    expect(String.fromCharCodes(saved!.body), '[2]');
  });

  test('a slow list that was never saved still waits for the server', () async {
    final slow = OfflineCachingClient(MockClient((_) async {
      await Future<void>.delayed(OfflineCachingClient.slowAfter + const Duration(milliseconds: 200));
      return http.Response('[3]', 200);
    }));
    expect((await slow.get(orders)).body, '[3]');
    expect(OfflineStatus.showingSavedFrom.value, isNull);
  });

  test('a scan made without signal is kept, per order and place, for 2 days', () async {
    expect(await DeliveryProof.load(12, atFarm: true), isNull);
    await DeliveryProof.save(12, atFarm: true);
    expect(await DeliveryProof.load(12, atFarm: true), isNotNull);
    // Not for another order, and not at the buyer's place.
    expect(await DeliveryProof.load(13, atFarm: true), isNull);
    expect(await DeliveryProof.load(12, atFarm: false), isNull);

    await DeliveryProof.save(12, atFarm: false, photoPath: '/tmp/a.jpg');
    expect((await DeliveryProof.load(12, atFarm: false))!.photoPath, '/tmp/a.jpg');
    final later = DateTime.now().add(const Duration(days: 3));
    expect(await DeliveryProof.load(12, atFarm: false, now: later), isNull);

    AuthService.currentUserData = {'user_id': 8};
    expect(await DeliveryProof.load(12, atFarm: true), isNull);
  });

  test('a busy server does not log the person out', () async {
    AuthService.adoptSession(access: 'a', refresh: 'r');
    await http.runWithClient(AuthService.refreshAccessToken, () => MockClient((_) async => http.Response('{}', 429)));
    expect(AuthService.sessionExpired.value, isFalse);
    await http.runWithClient(AuthService.refreshAccessToken, () => MockClient((_) async => http.Response('{}', 401)));
    expect(AuthService.sessionExpired.value, isTrue);
  });
}
