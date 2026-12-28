import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/buyer_order.dart';
import '../../providers/cart_provider.dart';
import '../../services/crop_service.dart';
import '../../utils/custom_crop.dart';
import '../../utils/delivery_estimate.dart' show SeenListings, knownListingForOrder, listingForOrder;
import 'add_to_cart_sheet.dart';
import 'buyer_session.dart';
import 'crop_details_screen.dart';
import 'listing_names.dart';
import 'marketplace_widgets.dart';
import '../../localization/app_phrases.dart';

// "Buy again": order the same listing as an earlier order, with the same kg.

/// "Onion (White)": the crop type with the listing title, when they differ.
String listingDisplayName(CropData crop) => crop.buyerDisplayName;

/// The crop calendar id of a listing. The live order list only sends the
/// calendar id, so without it an order can't be matched to its listing.
String? _calendarIdOf(CropData crop) => crop.calendarId;

/// The listing an order was placed for, from [listings]: by listing id, or
/// else by crop calendar id. Null when it isn't there. (The same lookup
/// the delivery estimate uses.)
CropData? findOrderListing(BuyerOrder order, List<CropData> listings) => listingForOrder(order, listings);

/// How an order is named on buyer screens: the crop type as the title and
/// the farmer's listing title as the description, as far as the order (or
/// its listing: in [listings], by default the last loaded feed or a copy
/// seen earlier this session) tells us.
({String title, String? description}) buyerOrderNames(BuyerOrder order, {List<CropData>? listings}) {
  final listing = listings != null ? findOrderListing(order, listings) : knownListingForOrder(order);
  if (listing != null) return (title: listing.buyerTitle, description: listing.buyerDescription);

  final listingTitle = order.listingTitle;
  // The crop type, or the farmer's typed crop name for an "Other" listing.
  final title = CustomCrop.displayName(order.cropTypeName, listingTitle ?? order.title) ??
      (order.listingId != null ? 'Listing #${order.listingId}' : 'Crop not specified');
  // For an "Other" listing only the words after the crop name ("Red").
  final description = (listingTitle != null && CustomCrop.isGenericType(order.cropTypeName))
      ? CustomCrop.splitTitle(listingTitle).extra
      : listingTitle;
  final sameAsTitle = description == null || description.trim().toLowerCase() == title.trim().toLowerCase();
  return (title: title, description: sameAsTitle ? null : description);
}

/// "Onion (White)" for an order (see [buyerOrderNames]).
String orderDisplayName(BuyerOrder order, {List<CropData>? listings}) {
  final names = buyerOrderNames(order, listings: listings);
  return names.description == null ? names.title : '${names.title} (${names.description})';
}

/// True when the order says which listing it came from, so it can be
/// ordered again.
bool canBuyAgain(BuyerOrder order) => order.listingId != null || order.calendarId != null;

/// Other listings of [cropType] that can be ordered now, without
/// [excludeListingId]. The same farmer's listings come first, then the
/// cheapest.
List<CropData> similarListings(
  List<CropData> listings, {
  required String? cropType,
  String? excludeListingId,
  String? preferFarmerId,
}) {
  final type = cropType?.trim().toLowerCase();
  if (type == null || type.isEmpty) return const [];
  final similar = listings
      .where((c) => c.listingId != excludeListingId)
      .where((c) => c.buyerTitle.trim().toLowerCase() == type)
      .where((c) => CartProvider.unavailableReason(c) == null)
      .toList();
  similar.sort((a, b) {
    final aSame = preferFarmerId != null && a.farmerId == preferFarmerId;
    final bSame = preferFarmerId != null && b.farmerId == preferFarmerId;
    if (aSame != bSame) return aSame ? -1 : 1;
    return a.price.compareTo(b.price);
  });
  return similar;
}

/// Loads the marketplace feed again while a small "checking" SnackBar shows.
/// Also refreshes cart prices and stock. On failure it tells the buyer why
/// (with [onRetry] as a Retry button) and returns null.
Future<List<CropData>?> reloadListingsWithProgress(
  BuildContext context, {
  String text = 'Checking the latest listings…',
  VoidCallback? onRetry,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  final progress = messenger.showSnackBar(
    SnackBar(
      duration: const Duration(minutes: 1),
      content: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: BuyerColors.onOrange),
          ),
          const SizedBox(width: 12),
          Expanded(child: TrText(text, maxLines: 2, overflow: TextOverflow.ellipsis)),
        ],
      ),
    ),
  );

  try {
    final listings = await CropService.loadMarketplaceListings();
    progress.close();
    if (context.mounted) {
      Provider.of<CartProvider>(context, listen: false).syncWithListings(listings);
    }
    return listings;
  } on MarketplaceException catch (e) {
    progress.close();
    if (!context.mounted) return null;
    if (e.needsLogin) {
      await BuyerSession.showSessionExpired(context, message: e.message);
      return null;
    }
    _showMessage(messenger, e.message, error: true, actionLabel: onRetry == null ? null : 'RETRY', onAction: onRetry);
    return null;
  } catch (e) {
    progress.close();
    debugPrint('Reloading listings failed: $e');
    _showMessage(
      messenger,
      'Couldn\'t check the latest listings. Please try again.',
      error: true,
      actionLabel: onRetry == null ? null : 'RETRY',
      onAction: onRetry,
    );
    return null;
  }
}

void _showMessage(
  ScaffoldMessengerState messenger,
  String message, {
  bool error = false,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: TrText(message),
        backgroundColor: error ? Colors.red[700] : null,
        duration: const Duration(seconds: 6),
        // A SnackBar with an action would otherwise stay until it is closed.
        persist: false,
        action: (actionLabel == null || onAction == null)
            ? null
            : SnackBarAction(label: actionLabel, textColor: Colors.orange[200], onPressed: onAction),
      ),
    );
}

/// The "Buy again" that is running (null when none), so a second tap
/// anywhere is ignored until the first one is done. [checking] is true
/// while it looks the listing up (the button shows a spinner) and false
/// once the add-to-cart sheet is open.
final ValueNotifier<({String key, bool checking})?> _running = ValueNotifier(null);

String _orderKey(BuyerOrder order) => '${order.id ?? order.displayCode}:${order.listingId ?? order.calendarId}';

/// Orders [order]'s listing again: opens the add-to-cart sheet with the
/// same kg (capped at the stock left). When the listing is gone, sold out
/// or has no stock set, a SnackBar says why and offers "See similar".
Future<void> buyAgain(BuildContext context, BuyerOrder order) async {
  if (_running.value != null) return;
  _running.value = (key: _orderKey(order), checking: true);
  try {
    // The navigator's context stays mounted even if the order card is
    // rebuilt or closed while the listings reload.
    await _buyAgain(Navigator.of(context, rootNavigator: true).context, order);
  } finally {
    _running.value = null;
  }
}

Future<void> _buyAgain(BuildContext context, BuyerOrder order) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  final linked = canBuyAgain(order);

  var listings = CropService.lastMarketplaceListings;
  var listing = findOrderListing(order, listings);

  // Not in the last loaded feed (or nothing loaded yet): load it again.
  if (listing == null && (linked || listings.isEmpty)) {
    final fresh = await reloadListingsWithProgress(
      context,
      text: 'Checking if ${orderDisplayName(order)} is still available…',
      onRetry: () => buyAgain(context, order),
    );
    if (fresh == null || !context.mounted) return;
    listings = fresh;
    listing = findOrderListing(order, listings);
  }

  if (listing != null && CartProvider.unavailableReason(listing) == null) {
    // Done checking: the button stops spinning (but stays disabled) while
    // the sheet is open.
    final current = _running.value;
    if (current != null) _running.value = (key: current.key, checking: false);
    await showAddToCartSheet(context, listing, initialKg: order.quantityKg);
    return;
  }

  // It can't be ordered again: say why, and offer the same crop elsewhere.
  // A listing that left the feed may still be known by name (SeenListings).
  final cropType = (listing ?? SeenListings.forOrder(order))?.buyerTitle ??
      CustomCrop.displayName(order.cropTypeName, order.listingTitle ?? order.title);
  final similar = similarListings(
    listings,
    cropType: cropType,
    excludeListingId: listing?.listingId ?? order.listingId?.toString(),
    preferFarmerId: listing?.farmerId ?? order.farmerId,
  );

  final String reason;
  if (listing != null) {
    reason = _unavailableText(listing);
  } else if (order.listingId == null && !listings.any((c) => _calendarIdOf(c) != null)) {
    // The order only has a calendar id (or nothing) and the feed can't be
    // matched by calendar, so we can't tell which listing it was.
    reason = 'This order doesn\'t say which listing it came from, so it can\'t be ordered again directly.';
  } else {
    reason = '${orderDisplayName(order)} is no longer listed. The farmer may have sold it all or closed the listing.';
  }
  final hint = similar.isEmpty
      ? (cropType == null ? '' : ' There are no other $cropType listings right now.')
      : ' Tap "See similar" for another $cropType listing.';

  _showMessage(
    messenger,
    '$reason$hint',
    actionLabel: similar.isEmpty ? null : 'See similar',
    onAction: similar.isEmpty
        ? null
        : () {
            if (!navigator.mounted) return;
            navigator.push(MaterialPageRoute(builder: (_) => CropDetailsScreen(crop: similar.first)));
          },
  );
}

/// Why a listing that is still in the feed can't be ordered now.
String _unavailableText(CropData crop) {
  final name = listingDisplayName(crop);
  switch (CartProvider.unavailableLabel(crop)) {
    case 'Fully reserved':
      return '$name is fully reserved right now.';
    case 'Sold out':
      return '$name is sold out right now.';
    case 'Stock not set':
      return 'The farmer hasn\'t set the available stock for $name yet.';
    default:
      return '$name can\'t be ordered right now.';
  }
}

/// Orange outlined "Buy again" button for an order card. Hidden when the
/// order doesn't say which listing it came from. While it is checking, it
/// shows a small spinner and ignores more taps.
class BuyAgainButton extends StatelessWidget {
  final BuyerOrder order;

  /// Closes the current route first (e.g. the order sheet), so the
  /// add-to-cart sheet and its messages aren't hidden behind it.
  final bool closeSheetFirst;

  const BuyAgainButton({super.key, required this.order, this.closeSheetFirst = false});

  void _onPressed(BuildContext context) {
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    if (closeSheetFirst) Navigator.of(context).pop();
    buyAgain(rootContext, order);
  }

  @override
  Widget build(BuildContext context) {
    if (!canBuyAgain(order)) return const SizedBox.shrink();
    return ValueListenableBuilder<({String key, bool checking})?>(
      valueListenable: _running,
      builder: (context, running, _) {
        final busy = running != null && running.checking && running.key == _orderKey(order);
        return OutlinedButton.icon(
          onPressed: running != null ? null : () => _onPressed(context),
          icon: busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: BuyerColors.orange),
                )
              : const Icon(Icons.replay, size: 18),
          label: TrText(busy ? 'Checking…' : 'Buy again', textAlign: TextAlign.center),
          style: OutlinedButton.styleFrom(
            foregroundColor: BuyerColors.dark,
            side: const BorderSide(color: BuyerColors.orange),
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            textStyle: const TextStyle(fontWeight: FontWeight.bold),
          ),
        );
      },
    );
  }
}
