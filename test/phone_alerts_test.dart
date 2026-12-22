import 'package:farmm/models/notification_model.dart';
import 'package:farmm/services/auth_service.dart';
import 'package:farmm/services/notification_service.dart';
import 'package:farmm/services/phone_alerts.dart';
import 'package:flutter_test/flutter_test.dart';

NotificationModel? _item(int id, {bool read = false}) => NotificationModel.fromServer({
      'notification_id': id,
      'kind': 'order.placed',
      'title': 'New order',
      'body': 'Maria ordered 50 kg of Eggplant.',
      'read_at': read ? '2026-12-21T02:05:00Z' : null,
      'created_at': '2026-12-21T02:00:00Z',
    });

void main() {
  tearDown(() {
    AuthService.isAuthenticated = false;
    AuthService.isBusinessSession = false;
    AuthService.isLogisticsSession = false;
  });

  test('nothing shows when logged out', () {
    final items = [_item(1)].whereType<NotificationModel>().toList();
    expect(PhoneAlerts.worthShowing(NotificationService.roleFarmer, items), isEmpty);
  });

  test('only the role that is logged in gets phone notifications', () {
    AuthService.isAuthenticated = true;
    AuthService.isBusinessSession = true;
    final items = [_item(1)].whereType<NotificationModel>().toList();
    expect(PhoneAlerts.currentService, same(NotificationService.buyer));
    expect(items, hasLength(1));
    expect(PhoneAlerts.worthShowing(NotificationService.roleBuyer, items), hasLength(1));
    expect(PhoneAlerts.worthShowing(NotificationService.roleFarmer, items), isEmpty);
    expect(PhoneAlerts.worthShowing(NotificationService.roleMover, items), isEmpty);
  });

  test('read items are left out', () {
    AuthService.isAuthenticated = true;
    AuthService.isLogisticsSession = true;
    final items = [_item(1, read: true), _item(2)].whereType<NotificationModel>().toList();
    expect(items, hasLength(2));
    expect(PhoneAlerts.currentService, same(NotificationService.mover));
    final shown = PhoneAlerts.worthShowing(NotificationService.roleMover, items);
    expect(shown.map((n) => n.serverId), [2]);
  });
}
