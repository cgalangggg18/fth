import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:farmm/theme/app_theme.dart';
import '../localization/app_phrases.dart';

/// Order receipt QR: the buyer shows it when the order arrives, and the
/// driver scans it before "Arrived" to be sure the right order reaches the
/// right buyer. The farmer shows a pickup QR the same way, scanned before
/// "Picked up" (the server then tells the buyer it is on its way).
///
/// The QR holds only the order number ("ANIHATID-ORDER:12"). The check runs
/// in the driver's app: it catches a wrong drop-off, but it is not a secret
/// code (the server has no delivery code yet), so it is not proof against
/// someone faking a QR.
const String _prefix = 'ANIHATID-ORDER:';

/// The farmer's pickup QR has its own prefix, so the buyer's QR can't be
/// used at the farm and the farmer's can't be used at the buyer's place.
const String _pickupPrefix = 'ANIHATID-PICKUP:';

String pickupQrData(int orderId) => '$_pickupPrefix$orderId';

/// The order number in a scanned farmer pickup QR, or null.
int? orderIdFromPickupQr(String? raw) => _idAfter(_pickupPrefix, raw);

int? _idAfter(String prefix, String? raw) {
  if (raw == null) return null;
  final text = raw.trim();
  if (!text.startsWith(prefix)) return null;
  final id = int.tryParse(text.substring(prefix.length));
  return id != null && id > 0 ? id : null;
}

String deliveryQrData(int orderId) => '$_prefix$orderId';

/// The order number in a scanned QR, or null when it isn't an AniHatid order QR.
int? orderIdFromQr(String? raw) => _idAfter(_prefix, raw);

/// Buyer: shows the order's QR big, for the driver to scan.
Future<void> showDeliveryQr(BuildContext context, {required int orderId, required String orderLabel, required Color accent}) =>
    _showQr(
      context,
      data: deliveryQrData(orderId),
      title: 'Delivery QR',
      note: 'When your order arrives, show this to the driver. They scan it to confirm it is your order.',
      orderLabel: orderLabel,
      accent: accent,
    );

/// Farmer: shows the order's pickup QR, for the driver to scan at the farm.
Future<void> showPickupQr(BuildContext context, {required int orderId, required String orderLabel, required Color accent}) =>
    _showQr(
      context,
      data: pickupQrData(orderId),
      title: 'Pickup QR',
      note: 'When the driver comes for this order, show this to them. They scan it to confirm they are taking the right order.',
      orderLabel: orderLabel,
      accent: accent,
    );

Future<void> _showQr(
  BuildContext context, {
  required String data,
  required String title,
  required String note,
  required String orderLabel,
  required Color accent,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: TrText(title, style: TextStyle(fontWeight: FontWeight.bold, color: accent)),
      content: SizedBox(
        width: 280,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TrText(note, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            // White behind the code so any scanner reads it.
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(12),
              child: QrImageView(
                data: data,
                version: QrVersions.auto,
                size: 220,
                backgroundColor: Colors.white,
                semanticsLabel: context.trf('QR code for {order}', {'order': orderLabel}),
              ),
            ),
            const SizedBox(height: 10),
            Text(orderLabel, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.text)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: TrText('Close', style: TextStyle(color: accent, fontWeight: FontWeight.bold)),
        ),
      ],
    ),
  );
}

/// How the driver's check ended.
enum DeliveryQrCheck {
  /// The buyer's QR is for this order.
  matched,

  /// The buyer couldn't show a QR and the driver confirmed it is the right buyer.
  skipped,
}

/// Driver: scans the buyer's QR for [orderId]. Null when the driver goes back.
Future<DeliveryQrCheck?> scanDeliveryQr(BuildContext context, {required int orderId, required Color accent}) {
  return Navigator.push<DeliveryQrCheck>(
    context,
    MaterialPageRoute(builder: (_) => _ScanScreen(orderId: orderId, accent: accent)),
  );
}

/// Driver: scans the farmer's pickup QR for [orderId] before Picked up.
/// Null when the driver goes back.
Future<DeliveryQrCheck?> scanPickupQr(BuildContext context, {required int orderId, required Color accent}) {
  return Navigator.push<DeliveryQrCheck>(
    context,
    MaterialPageRoute(builder: (_) => _ScanScreen(orderId: orderId, accent: accent, atFarm: true)),
  );
}

class _ScanScreen extends StatefulWidget {
  final int orderId;
  final Color accent;

  /// True at the farm (the farmer's pickup QR), false at the buyer's place.
  final bool atFarm;
  const _ScanScreen({required this.orderId, required this.accent, this.atFarm = false});

  @override
  State<_ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<_ScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  /// Why the last code didn't match, shown above the camera.
  String? _problem;
  Map<String, Object?>? _problemValues;
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final code in capture.barcodes) {
      final raw = code.rawValue;
      if (raw == null) continue;
      final id = widget.atFarm ? orderIdFromPickupQr(raw) : orderIdFromQr(raw);
      if (id == widget.orderId) {
        _done = true;
        Navigator.pop(context, DeliveryQrCheck.matched);
        return;
      }
      setState(() {
        _problemValues = null;
        if (id == null && widget.atFarm && orderIdFromQr(raw) != null) {
          _problem = 'This is the buyer\'s delivery QR. Ask the farmer for the pickup QR.';
        } else if (id == null && !widget.atFarm && orderIdFromPickupQr(raw) != null) {
          _problem = 'This is the farmer\'s pickup QR. Ask the buyer for the delivery QR.';
        } else if (id == null) {
          _problem = 'This is not an AniHatid order QR.';
        } else {
          _problem = widget.atFarm
              ? 'This QR is for Order #{other}, not Order #{order}. Check that you are taking the right order.'
              : 'This QR is for Order #{other}, not Order #{order}. Check that you are at the right buyer.';
          _problemValues = {'other': id, 'order': widget.orderId};
        }
      });
    }
  }

  Future<void> _skip() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const TrText('Continue without the QR?'),
        content: TrText(
          widget.atFarm
              ? 'Only do this if the farmer can\'t show the QR and you are sure this is the produce of Order #{order}.'
              : 'Only do this if the buyer can\'t show the QR and you are sure this is the buyer of Order #{order}.',
          values: {'order': widget.orderId},
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: TrText('Yes, continue', style: TextStyle(color: widget.accent, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (sure == true && mounted) {
      _done = true;
      Navigator.pop(context, DeliveryQrCheck.skipped);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: TrText(
          widget.atFarm ? 'Scan the farmer\'s QR • Order #{order}' : 'Scan the buyer\'s QR • Order #{order}',
          values: {'order': widget.orderId},
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                MobileScanner(controller: _controller, onDetect: _onDetect),
                // Where to hold the code.
                IgnorePointer(
                  child: Container(
                    width: 240,
                    height: 240,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white, width: 3),
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
                if (_problem != null)
                  Positioned(
                    top: 16,
                    left: 16,
                    right: 16,
                    child: Semantics(
                      liveRegion: true,
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: const Color(0xFFC62828), borderRadius: BorderRadius.circular(12)),
                        child: TrText(
                          _problem!,
                          values: _problemValues,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TrText(
                    widget.atFarm
                        ? 'Ask the farmer to open the order and tap "Show pickup QR".'
                        : 'Ask the buyer to open the order and tap "Show delivery QR".',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _skip,
                    style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(48, 48)),
                    child: TrText(widget.atFarm ? 'The farmer can\'t show a QR' : 'The buyer can\'t show a QR'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
