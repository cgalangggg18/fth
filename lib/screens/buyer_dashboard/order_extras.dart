import 'dart:typed_data';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../models/buyer_order.dart';
import '../../services/buyer_order_ratings.dart';
import '../../utils/delivery_estimate.dart' show buyerOrderStatusLabel;
import 'buyer_session.dart';
import 'marketplace_widgets.dart';
import '../../localization/app_phrases.dart';

/// Stable key of an order for the ratings store.
String orderRatingKey(BuyerOrder order) => order.id?.toString() ?? order.displayCode;

/// "Rate farmer" after delivery (or the stars already given, with Edit).
class RateFarmerButton extends StatelessWidget {
  final BuyerOrder order;
  final String? farmerId;
  final String? farmerName;

  const RateFarmerButton({super.key, required this.order, required this.farmerId, this.farmerName});

  Future<void> _rate(BuildContext context) async {
    final ratings = OrderRatings.instance;
    final key = orderRatingKey(order);
    final existing = ratings.forOrder(key);
    final result = await showDialog<(int, String)>(
      context: context,
      builder: (_) => _RatingDialog(
        farmerName: farmerName ?? order.farmName ?? 'the farmer',
        initialStars: existing?.stars ?? 0,
        initialReview: existing?.review ?? '',
      ),
    );
    if (result == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await ratings.save(FarmerRating(
      orderKey: key,
      farmerId: farmerId ?? '',
      stars: result.$1,
      review: result.$2,
      ratedAt: DateTime.now(),
    ));
    messenger?.showSnackBar(SnackBar(
      content: TrText(ok ? 'Thanks! Your rating was saved.' : 'Couldn\'t save your rating. Please try again.'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: OrderRatings.instance,
      builder: (context, _) {
        final rating = OrderRatings.instance.forOrder(orderRatingKey(order));
        if (rating == null) {
          return OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 48),
              foregroundColor: BuyerColors.orange,
              side: const BorderSide(color: BuyerColors.orange),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => _rate(context),
            icon: const Icon(Icons.star_border),
            label: const TrText('Rate farmer'),
          );
        }
        return InkWell(
          onTap: () => _rate(context),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                for (var i = 1; i <= 5; i++)
                  Icon(i <= rating.stars ? Icons.star : Icons.star_border, color: Colors.amber, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: TrText(
                    rating.review.isEmpty ? 'Your rating' : rating.review,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppColors.ink(Colors.grey.shade800), fontSize: 13),
                  ),
                ),
                const TrText('Edit', style: TextStyle(color: BuyerColors.orange)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RatingDialog extends StatefulWidget {
  final String farmerName;
  final int initialStars;
  final String initialReview;

  const _RatingDialog({required this.farmerName, required this.initialStars, required this.initialReview});

  @override
  State<_RatingDialog> createState() => _RatingDialogState();
}

class _RatingDialogState extends State<_RatingDialog> {
  late int _stars = widget.initialStars;
  late final TextEditingController _review = TextEditingController(text: widget.initialReview);

  @override
  void dispose() {
    _review.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: TrText('Rate ${widget.farmerName}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  tooltip: '$i star${i == 1 ? '' : 's'}',
                  onPressed: () => setState(() => _stars = i),
                  icon: Icon(i <= _stars ? Icons.star : Icons.star_border, color: Colors.amber, size: 32),
                ),
            ],
          ),
          TextField(
            controller: _review,
            maxLines: 3,
            maxLength: 500,
            decoration: const InputDecoration(hintText: 'Write a short review (optional)'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const TrText('Cancel')),
        TextButton(
          onPressed: _stars == 0 ? null : () => Navigator.pop(context, (_stars, _review.text.trim())),
          child: const TrText('Submit', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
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
