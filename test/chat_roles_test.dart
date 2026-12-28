import 'package:farmm/models/conversation_models.dart';
import 'package:farmm/models/notification_model.dart';
import 'package:farmm/widgets/chat/chat_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(ChatDirectory.clear);

  test('each role has its own colour', () {
    expect(ChatRoleStyle.of(const ChatParticipant(name: 'A', role: 'Farmer')), ChatRoleStyle.farmer);
    expect(ChatRoleStyle.of(const ChatParticipant(name: 'B', role: 'Bulk_Buyer')), ChatRoleStyle.buyer);
    expect(ChatRoleStyle.of(const ChatParticipant(name: 'C', role: 'Mover_Manager')), ChatRoleStyle.logistics);
    expect(ChatRoleStyle.of(const ChatParticipant(name: 'D', role: 'Bulk_Buyer', isMock: true)), ChatRoleStyle.testBuyer);
    expect(ChatRoleStyle.of(const ChatParticipant(name: 'Unavailable user')), ChatRoleStyle.unknown);
  });

  test('a logistics manager shows as their company once an order names it', () {
    const manager = ChatParticipant(userId: '90', name: 'Christian Nacpil Dela Cruz', role: 'Mover_Manager');
    expect(ChatDirectory.displayName(manager), 'Christian Nacpil Dela Cruz');
    ChatDirectory.rememberCompany('90', 'Juan Haulers');
    expect(ChatDirectory.displayName(manager), 'Juan Haulers');
    expect(ChatDirectory.companyOf(manager), 'Juan Haulers');

    // Only logistics accounts get a company name.
    const farmer = ChatParticipant(userId: '90', name: 'Christian', role: 'Farmer');
    expect(ChatDirectory.displayName(farmer), 'Christian');
  });

  test('initials', () {
    expect(ChatRoleAvatar.initialsOf('Juan Haulers'), 'JH');
    expect(ChatRoleAvatar.initialsOf('Maria'), 'M');
    expect(ChatRoleAvatar.initialsOf('  '), '');
  });

  test('notification icons take the colour of who caused them', () {
    NotificationModel n(String kind) =>
        NotificationModel.fromServer({'notification_id': 1, 'kind': kind, 'title': 't', 'body': '', 'data': {}})!;
    expect(n('order.proposed').senderRole, 'Bulk_Buyer');
    expect(n('order.accepted').senderRole, 'Farmer');
    expect(n('delivery.chosen').senderRole, 'Mover_Manager');
    expect(n('payout.sent').senderRole, isNull);
    expect(ChatRoleStyle.ofRole('Mover_Manager'), ChatRoleStyle.logistics);
  });
}
