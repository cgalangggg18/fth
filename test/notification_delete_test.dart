import 'package:farmm/models/notification_model.dart';
import 'package:farmm/services/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

NotificationModel alert(String id) =>
    NotificationModel(id: id, type: AlertType.soldOut, title: 'Sold out: $id', message: 'Add stock.');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('deleted notifications leave the list and stay deleted for the account', () async {
    final s = NotificationService.mover;
    s.reset();
    await s.attachUser('7');
    s.replaceAlerts('test', [alert('a'), alert('b')]);
    expect(s.notifications.length, 2);

    await s.delete(['a']);
    expect(s.notifications.map((n) => n.id), ['b']);
    expect(s.unreadCount, 1);

    // Same account again on this phone: still deleted.
    s.reset();
    await s.attachUser('7');
    s.replaceAlerts('test', [alert('a'), alert('b')]);
    expect(s.notifications.map((n) => n.id), ['b']);

    await s.deleteAll();
    expect(s.notifications, isEmpty);
    s.reset();
  });

  test('a deleted alert that resolved shows again when the problem comes back', () async {
    final s = NotificationService.mover;
    s.reset();
    await s.attachUser('8');
    s.replaceAlerts('test', [alert('a')], forgetResolved: true);
    await s.delete(['a']);
    s.replaceAlerts('test', [], forgetResolved: true);
    s.replaceAlerts('test', [alert('a')], forgetResolved: true);
    expect(s.notifications.map((n) => n.id), ['a']);
    s.reset();
  });
}
