import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../models/buyer_order.dart';
import '../ratings/rate_orders_screen.dart';
import '../../utils/delivery_estimate.dart' show buyerOrderStatusLabel;
import 'buyer_session.dart';
import 'marketplace_widgets.dart';
import '../../localization/app_phrases.dart';

/// "Rate this Order" on a Completed v3 Order: opens the rating screen
/// (Ratings are kept on the server, capstone ticket 37).
class RateOrderButton extends StatelessWidget {
  final int orderId;

  const RateOrderButton({super.key, required this.orderId});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        foregroundColor: BuyerColors.orange,
        side: const BorderSide(color: BuyerColors.orange),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      onPressed: () => openRateOrder(context, orderId),
      icon: const Icon(Icons.star_border),
      label: const TrText('Rate this Order'),
    );
  }
}

/// "View / Download order summary": a one-page PDF for the buyer's records
/// (share sheet on phones, download on web).
class OrderSummaryButton extends StatefulWidget {
  final BuyerOrder order;
  final String? title;
  final String? seller;

  const OrderSummaryButton({super.key, required this.order, this.title, this.seller});

  @override
  State<OrderSummaryButton> createState() => _OrderSummaryButtonState();
}

class _OrderSummaryButtonState extends State<OrderSummaryButton> {
  bool _busy = false;

  Future<void> _open() async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      final bytes = await buildOrderSummaryPdf(widget.order, title: widget.title, seller: widget.seller);
      await Printing.sharePdf(bytes: bytes, filename: 'AniHatid-Order-${widget.order.displayCode.replaceAll(RegExp(r'[^A-Za-z0-9-]'), '')}.pdf');
    } catch (e) {
      messenger?.showSnackBar(const SnackBar(content: TrText('Couldn\'t create the order summary. Please try again.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: _busy ? null : _open,
      icon: _busy
          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.receipt_long_outlined, color: BuyerColors.orange),
      label: const TrText('View / Download order summary', style: TextStyle(color: BuyerColors.orange)),
    );
  }
}

/// One-page PDF order summary.
Future<Uint8List> buildOrderSummaryPdf(BuyerOrder order, {String? title, String? seller}) async {
  final doc = pw.Document(title: 'Order ${order.displayCode}', author: 'AniHatid');
  // Plain "PHP": the built-in PDF font has no peso sign.
  final money = NumberFormat.currency(locale: 'en_US', symbol: 'PHP ', decimalDigits: 2);
  final dateFmt = DateFormat('MMM d, yyyy h:mm a');
  const orange = PdfColor.fromInt(0xFFF57C00);
  final buyer = BuyerSession.businessName();

  pw.Widget row(String label, String value, {bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(label, style: pw.TextStyle(fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
            pw.Text(value, style: pw.TextStyle(fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
          ],
        ),
      );

  final kg = order.quantityKg;
  final price = order.pricePerKg;
  final total = order.total ?? ((kg != null && price != null) ? kg * price : null);

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('AniHatid', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: orange)),
          pw.Text('Order Summary', style: const pw.TextStyle(fontSize: 14)),
          pw.SizedBox(height: 16),
          row('Order', order.displayCode, bold: true),
          if (order.createdAt != null) row('Placed', dateFmt.format(order.createdAt!.toLocal())),
          row('Status', buyerOrderStatusLabel(order)),
          if (buyer != null && buyer.isNotEmpty) row('Buyer', buyer),
          if (seller != null && seller.isNotEmpty) row('Farmer / farm', seller),
          row('Fulfilment', 'Delivery'),
          if (order.deliveryCompany != null) row('Delivery company', order.deliveryCompany!),
          if (order.deliveryDate != null) row('Delivery date', DateFormat('MMM d, yyyy').format(order.deliveryDate!)),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            headers: ['Item', 'Quantity', 'Price / kg', 'Amount'],
            data: [
              [
                title ?? order.title ?? 'Crop',
                kg == null ? '-' : '${kg.toStringAsFixed(2)} kg',
                price == null ? '-' : money.format(price),
                total == null ? '-' : money.format(total),
              ],
            ],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: orange),
            cellAlignments: {
              1: pw.Alignment.centerRight,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
            },
          ),
          pw.SizedBox(height: 12),
          if (total != null) row('Total', money.format(total), bold: true),
          pw.Spacer(),
          pw.Text(
            'Generated ${dateFmt.format(DateTime.now())} from the AniHatid app. '
            'Delivery fees, if any, are billed separately by the delivery company.',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}

/// Proof of delivery: a one-page PDF with the photo the delivery company
/// took when the order arrived, the arrival time and the order details.
/// [photo] is the arrival photo's bytes (null when it couldn't be loaded).
Future<Uint8List> buildProofOfDeliveryPdf(
  BuyerOrder order, {
  String? title,
  String? seller,
  Uint8List? photo,
}) async {
  final doc = pw.Document(title: 'Proof of delivery ${order.displayCode}', author: 'AniHatid');
  final dateFmt = DateFormat('MMM d, yyyy h:mm a');
  const orange = PdfColor.fromInt(0xFFF57C00);
  final buyer = BuyerSession.businessName();

  pw.Widget row(String label, String value, {bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(width: 130, child: pw.Text(label, style: const pw.TextStyle(color: PdfColors.grey800))),
            pw.Expanded(
              child: pw.Text(value, style: pw.TextStyle(fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
            ),
          ],
        ),
      );

  pw.ImageProvider? image;
  if (photo != null) {
    try {
      image = pw.MemoryImage(photo);
    } catch (_) {
      image = null;
    }
  }
  final kg = order.quantityKg;

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('AniHatid', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: orange)),
          pw.Text('Proof of Delivery', style: const pw.TextStyle(fontSize: 14)),
          pw.SizedBox(height: 16),
          row('Order', order.displayCode, bold: true),
          row('Item', [title ?? order.title ?? 'Crop', if (kg != null) '${kg.toStringAsFixed(2)} kg'].join(', ')),
          if (seller != null && seller.isNotEmpty) row('From (farmer / farm)', seller),
          if (buyer != null && buyer.isNotEmpty) row('Delivered to', buyer),
          if (order.deliveryCompany != null || order.moverName != null)
            row('Delivered by', order.deliveryCompany ?? order.moverName!),
          if (order.pickedUpAt != null) row('Picked up at the farm', dateFmt.format(order.pickedUpAt!.toLocal())),
          row('Arrived at the buyer', order.arrivedAt == null ? 'Not recorded' : dateFmt.format(order.arrivedAt!.toLocal()), bold: true),
          row('Status', buyerOrderStatusLabel(order)),
          pw.SizedBox(height: 16),
          pw.Text('Photo taken on arrival', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          if (image != null)
            pw.Expanded(child: pw.Center(child: pw.Image(image, fit: pw.BoxFit.contain)))
          else
            pw.Text(
              'The arrival photo could not be added. Open the order in the app to see it.',
              style: const pw.TextStyle(color: PdfColors.grey700),
            ),
          pw.SizedBox(height: 12),
          pw.Text(
            'Generated ${dateFmt.format(DateTime.now())} from the AniHatid app. '
            'The photo and arrival time were recorded by the delivery company when the order arrived.',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}

/// Downloads [url] (the arrival photo); null when it can't be loaded.
Future<Uint8List?> downloadArrivalPhoto(String url) async {
  try {
    final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
    return response.bodyBytes;
  } catch (_) {
    return null;
  }
}
