import 'package:farmm/widgets/delivery_qr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the delivery QR holds the order number and reads back', () {
    expect(deliveryQrData(12), 'ANIHATID-ORDER:12');
    expect(orderIdFromQr('ANIHATID-ORDER:12'), 12);
    expect(orderIdFromQr(' ANIHATID-ORDER:12 '), 12);
  });

  test('other codes are not order QRs', () {
    expect(orderIdFromQr('https://example.com'), isNull);
    expect(orderIdFromQr('ANIHATID-ORDER:abc'), isNull);
    expect(orderIdFromQr('ANIHATID-ORDER:0'), isNull);
    expect(orderIdFromQr(null), isNull);
  });

  test('the farmer pickup QR is a different code from the buyer QR', () {
    expect(pickupQrData(12), 'ANIHATID-PICKUP:12');
    expect(orderIdFromPickupQr('ANIHATID-PICKUP:12'), 12);
    // The two can't be swapped.
    expect(orderIdFromPickupQr(deliveryQrData(12)), isNull);
    expect(orderIdFromQr(pickupQrData(12)), isNull);
    expect(orderIdFromPickupQr('ANIHATID-PICKUP:0'), isNull);
    expect(orderIdFromPickupQr(null), isNull);
  });
}
