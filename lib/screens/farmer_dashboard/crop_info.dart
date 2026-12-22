import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../localization/app_phrases.dart';
import '../../models/crop_opex.dart' show OpexCrop;
import '../../models/farmer_listing_model.dart';
import '../../models/farmer_order_model.dart';
import '../../services/farm_service.dart';
import '../../services/listing_management_service.dart' show ListingCalendar;
import '../../widgets/drop_section.dart';
import 'farmer_crop_detail_sheet.dart' show CropSection;
import 'farmer_orders_tab.dart';

const Color _green = Color(0xFF4CAF50);
const Color _darkGreen = Color(0xFF2E7D32);
final NumberFormat _kg = NumberFormat('#,##0.##');
final NumberFormat _peso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);
final DateFormat _day = DateFormat('MMM d, y');

/// Opens the crop sheet of a listing at one of its sections.
typedef OpenCropSheet = Future<void> Function(FarmerListingModel listing, CropSection section);

/// The listing's real farm name (listings only carry farm_id), or null.
String? farmLabelOf(FarmerListingModel item) {
  final id = item.farmId;
  if (id != null) {
    final farm = FarmService.instance.farms.where((f) => f.id == id).firstOrNull;
    if (farm != null && farm.name.isNotEmpty) return farm.name;
    return 'Farm #$id';
  }
  // FarmerListingModel falls back to 'My Farm' when the server sent no name.
  return item.farmName == 'My Farm' ? null : item.farmName;
}

/// The orders in [orders] that are for [listing].
List<FarmerOrderModel> ordersForListing(Iterable<FarmerOrderModel> orders, FarmerListingModel listing) => [
      for (final o in orders)
        if ((listing.cropId != null && o.cropId == listing.cropId) ||
            o.items.any((i) => i.listingId != null && i.listingId == listing.listingId))
          o,
    ];

/// One icon-and-text line of a crop's details.
class CropDetailLine extends StatelessWidget {
  final IconData icon;
  final String text;
  final Map<String, Object?>? values;
  final Color? color;

  const CropDetailLine(this.icon, this.text, {super.key, this.values, this.color});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 16, color: color ?? AppColors.ink(Colors.grey.shade600)),
            const SizedBox(width: 8),
            Expanded(
              child: TrText(
                text,
                values: values,
                style: TextStyle(fontSize: 13, color: color ?? AppColors.text, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      );
}

/// Calendar, Pricing, Photos and Manage: straight to a part of the crop sheet.
class CropActionButtons extends StatelessWidget {
  final void Function(CropSection section) onOpen;

  const CropActionButtons({super.key, required this.onOpen});

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _button(Icons.calendar_month_outlined, 'Calendar', CropSection.calendar),
          _button(Icons.sell_outlined, 'Pricing', CropSection.pricing),
          _button(Icons.photo_camera_outlined, 'Photos', CropSection.photos),
          _button(Icons.tune, 'Manage', CropSection.overview, filled: true),
        ],
      );

  Widget _button(IconData icon, String label, CropSection section, {bool filled = false}) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    final child = Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 16),
      const SizedBox(width: 6),
      TrText(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
    ]);
    return filled
        ? ElevatedButton(
            onPressed: () => onOpen(section),
            style: ElevatedButton.styleFrom(
              backgroundColor: _green,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 40),
              shape: shape,
            ),
            child: child,
          )
        : OutlinedButton(
            onPressed: () => onOpen(section),
            style: OutlinedButton.styleFrom(
              foregroundColor: _darkGreen,
              side: const BorderSide(color: _green),
              minimumSize: const Size(0, 40),
              shape: shape,
            ),
            child: child,
          );
  }
}

/// A crop's details: status, stock, price, farm, planting and harvest dates.
class CropDetails extends StatelessWidget {
  final FarmerListingModel listing;

  /// Null while the crop calendar is unknown.
  final ListingCalendar? calendar;
  final void Function(CropSection section) onOpen;

  const CropDetails({super.key, required this.listing, required this.calendar, required this.onOpen});

  static String? _range(DateTime? start, DateTime? end) {
    if (start == null && end == null) return null;
    if (start == null || end == null || start == end) return _day.format((start ?? end)!);
    return '${_day.format(start)} – ${_day.format(end)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = calendar;
    final preorder = listing.isSoldOut && (c?.setsUpPreorders ?? false);
    final (IconData icon, String status, Color color) = !listing.isActive
        ? (Icons.visibility_off, 'Hidden from buyers', Colors.grey.shade700)
        : preorder
            ? (Icons.schedule_rounded, 'Pre-order', const Color(0xFFE65100))
            : listing.isSoldOut
                ? (Icons.remove_shopping_cart_outlined, 'Sold out', Colors.red)
                : (Icons.visibility, 'On sale', _darkGreen);
    final farm = [
      ?farmLabelOf(listing),
      if ((listing.batchNumber ?? '').isNotEmpty) listing.batchNumber!,
    ].join(' • ');
    final planting = _range(c?.plantingStart, c?.plantingEnd);
    final harvest = _range(c?.harvestingStart, c?.harvestingEnd);
    final expected = c?.expectedQuantityKg ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CropDetailLine(icon, status, color: color),
        CropDetailLine(Icons.inventory_2_outlined, '{kg} kg available', values: {'kg': _kg.format(listing.availableStockKg)}),
        CropDetailLine(Icons.sell_outlined, '{price} per kg', values: {'price': _peso.format(listing.pricePerKg)}),
        if (farm.isNotEmpty) CropDetailLine(Icons.agriculture_outlined, farm),
        if (planting != null) CropDetailLine(Icons.grass_rounded, 'Planting: {dates}', values: {'dates': planting}),
        if (c != null)
          harvest == null
              ? const CropDetailLine(Icons.event_outlined, 'No harvest dates yet')
              : CropDetailLine(Icons.event_outlined, 'Harvest: {dates}', values: {'dates': harvest}),
        if (expected > 0)
          CropDetailLine(Icons.scale_outlined, 'Expected harvest: {kg} kg', values: {'kg': _kg.format(expected)}),
        const SizedBox(height: 6),
        CropActionButtons(onOpen: onOpen),
      ],
    );
  }
}

/// The orders of one crop as short rows; tap one to see the whole order.
class CropOrders extends StatelessWidget {
  final FarmerOrdersController controller;
  final List<FarmerOrderModel> orders;

  const CropOrders({super.key, required this.controller, required this.orders});

  @override
  Widget build(BuildContext context) {
    if (!controller.loadedOnce) {
      return CropDetailLine(
        controller.error == null ? Icons.hourglass_empty : Icons.cloud_off_outlined,
        controller.error == null ? 'Loading orders…' : 'Couldn\'t load your orders',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (orders.isEmpty) const CropDetailLine(Icons.shopping_bag_outlined, 'No orders for this crop yet'),
        for (final o in orders) _row(context, o),
        if (controller.hasMore)
          const CropDetailLine(Icons.info_outline, 'Older orders are in the Orders tab.'),
      ],
    );
  }

  Widget _row(BuildContext context, FarmerOrderModel o) {
    final colors = orderStatusColors(o.statusGroup);
    return InkWell(
      onTap: () => showFarmerOrderDetailSheet(context, o, estimate: controller.deliveryEstimateFor(o)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [o.displayId, if (o.quantityKg != null) '${_kg.format(o.quantityKg)} kg'].join(' • '),
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
                  ),
                  TrText(
                    o.buyerDisplayName ?? 'Buyer name not provided',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: colors.bg, borderRadius: BorderRadius.circular(20)),
                child: TrText(
                  o.statusLabel,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: colors.fg),
                ),
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.grey, size: 20),
          ],
        ),
      ),
    );
  }
}

/// The "Crop details" and "Orders" dropdowns, used in the Crops tab and on
/// the crop's own page.
List<Widget> cropInfoSections({
  required OpexCrop crop,
  required FarmerListingModel listing,
  required FarmerOrdersController orders,
  required void Function(CropSection section) onOpen,
}) {
  final mine = ordersForListing(orders.orders, listing);
  final toAnswer = mine.where((o) => o.needsAnswer).length;
  return [
    DropSection(
      key: const ValueKey('Crop details'),
      icon: Icons.eco_outlined,
      title: 'Crop details',
      summary: '{kg} kg available • {price} per kg',
      summaryValues: {'kg': _kg.format(listing.availableStockKg), 'price': _peso.format(listing.pricePerKg)},
      child: CropDetails(listing: listing, calendar: crop.calendar, onOpen: onOpen),
    ),
    DropSection(
      key: const ValueKey('Orders'),
      icon: Icons.shopping_bag_outlined,
      title: 'Orders',
      summary: !orders.loadedOnce
          ? (orders.error == null ? 'Loading orders…' : 'Couldn\'t load your orders')
          : toAnswer > 0
              ? '{count} waiting for your answer'
              : (mine.isEmpty ? 'No orders for this crop yet' : (mine.length == 1 ? '1 order' : '{count} orders')),
      summaryValues: {'count': toAnswer > 0 ? toAnswer : mine.length},
      child: CropOrders(controller: orders, orders: mine),
    ),
  ];
}
