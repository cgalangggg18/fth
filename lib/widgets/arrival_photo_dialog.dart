import 'package:flutter/material.dart';
import '../localization/app_phrases.dart';

/// Shows the photo taken when order [orderId] arrived, from a short-lived
/// [url] the server gave (it works for 5 minutes). Used by the buyer, the
/// farmer and the logistics company.
Future<void> showArrivalPhotoDialog(BuildContext context, {required int orderId, required String url, required Color accent}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: TrText(
                    'Arrival photo • Order #{id}',
                    values: {'id': orderId},
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                IconButton(tooltip: ctx.tr('Close'), icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.6),
            child: InteractiveViewer(
              child: Image.network(
                url,
                fit: BoxFit.contain,
                loadingBuilder: (context, child, progress) => progress == null
                    ? child
                    : SizedBox(height: 220, child: Center(child: CircularProgressIndicator(color: accent))),
                errorBuilder: (context, error, stack) => const SizedBox(
                  height: 160,
                  child: Center(child: TrText('Couldn\'t load the photo. Close and try again.')),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    ),
  );
}
