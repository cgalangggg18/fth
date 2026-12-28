import 'package:farmm/screens/sms_settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('SMS settings are read as the guide shows them', () {
    final s = SmsSettings.fromJson({
      'enabled': true,
      'language': 'en',
      'languages': ['en'],
      'kinds': ['order.proposed', 'payout.sent'],
      'available_kinds': [
        {'kind': 'order.proposed', 'label': 'A Buyer proposes an Order', 'default': true},
        {'kind': 'payout.sent', 'label': 'A Payout is sent', 'default': true},
      ],
      'default_kinds': ['order.proposed', 'payout.sent'],
      'phone_number': '+639171234567',
      'phone_verified': true,
    });
    expect(s.enabled, isTrue);
    expect(s.kinds, {'order.proposed', 'payout.sent'});
    expect(s.available.first.label, 'A Buyer proposes an Order');
    expect(s.phoneVerified, isTrue);
  });
}
