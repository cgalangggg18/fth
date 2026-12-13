import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../services/crop_service.dart';
import '../../providers/cart_provider.dart';
import '../../utils/crop_status.dart';
import 'add_to_cart_sheet.dart';
import 'cart_screen.dart';
import 'marketplace_widgets.dart';

class CropDetailsScreen extends StatelessWidget {
  final CropData crop;
  const CropDetailsScreen({super.key, required this.crop});

  @override
  Widget build(BuildContext context) {
    final status = CropStatusResolver.of(crop);
    final days = CropStatusResolver.daysToHarvest(crop);
    final fmt = DateFormat('MMMM d, yyyy');
    final cart = Provider.of<CartProvider>(context);
    final inCartKg = cart.quantityFor(crop.listingId);
    final unavailable = CartProvider.unavailableLabel(crop);
    final String availableText;
    if (!crop.hasAvailableKg) {
      availableText = 'Not set';
    } else if (crop.availableKg <= 0) {
      availableText = 'Sold out';
    } else {
      availableText = BuyerFormat.kg(crop.availableKg);
    }

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 280,
            pinned: true,
            backgroundColor: Colors.white,
            foregroundColor: Colors.black,
            actions: [
              IconButton(
                tooltip: 'Cart',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CartScreen()),
                ),
                icon: Badge(
                  isLabelVisible: cart.itemCount > 0,
                  label: Text('${cart.itemCount}'),
                  child: const Icon(Icons.shopping_cart_outlined),
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  CropPhoto(crop: crop, iconSize: 96),
                  Positioned(left: 16, bottom: 16, child: CropStatusBadge(status: status, solid: true)),
                  if (unavailable != null)
                    Positioned(right: 16, bottom: 16, child: UnavailableBadge(label: unavailable)),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(crop.name, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            BuyerFormat.peso(crop.price),
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.orange),
                          ),
                          Text('per kg', style: TextStyle(color: Colors.grey[600], fontSize: 13)),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Farmer
                  _Section(
                    title: 'Farmer',
                    children: [
                      _DetailRow(icon: Icons.person_outline, label: 'Farmer', value: crop.farmerName ?? 'Not provided'),
                      if (crop.farmName != null)
                        _DetailRow(icon: Icons.agriculture_outlined, label: 'Farm', value: crop.farmName!),
                      _DetailRow(icon: Icons.place_outlined, label: 'Location', value: crop.farmLocation ?? 'Not provided'),
                    ],
                  ),

                  // Crop calendar
                  _Section(
                    title: 'Crop Calendar',
                    trailing: CropStatusBadge(status: status),
                    children: [
                      _DetailRow(
                        icon: Icons.grass,
                        label: 'Planting date',
                        value: crop.hasPlantingDate ? fmt.format(crop.plantingDate) : 'Not set',
                      ),
                      _DetailRow(
                        icon: Icons.event_available,
                        label: 'Expected harvest',
                        value: crop.hasHarvestDate ? fmt.format(crop.harvestDate) : 'Not set',
                        valueColor: status.color,
                      ),
                      if (crop.hasHarvestDate && crop.harvestPeriod.trim().isNotEmpty)
                        _DetailRow(icon: Icons.wb_sunny_outlined, label: 'Harvest period', value: crop.harvestPeriod),
                      _DetailRow(
                        icon: Icons.timeline,
                        label: 'Growth stage',
                        value: crop.growthStage.trim().isEmpty ? 'Not set' : crop.growthStage,
                      ),
                      if (days != null && status != CropStatus.ready)
                        _DetailRow(
                          icon: Icons.hourglass_bottom,
                          label: 'Time to harvest',
                          value: days == 1 ? '1 day' : '$days days',
                          valueColor: status.color,
                        ),
                    ],
                  ),

                  // Product
                  _Section(
                    title: 'Product Details',
                    children: [
                      _DetailRow(
                        icon: Icons.inventory_2_outlined,
                        label: 'Available quantity',
                        value: availableText,
                        valueColor: unavailable != null ? Colors.red[700] : null,
                      ),
                      if (crop.expectedQuantityKg != null && crop.expectedQuantityKg! > 0)
                        _DetailRow(
                          icon: Icons.agriculture_outlined,
                          label: 'Expected harvest qty',
                          value: BuyerFormat.kg(crop.expectedQuantityKg!),
                        ),
                      if (crop.batchNumber.isNotEmpty)
                        _DetailRow(icon: Icons.qr_code_2, label: 'Batch number', value: crop.batchNumber),
                      if (inCartKg > 0)
                        _DetailRow(
                          icon: Icons.shopping_cart_outlined,
                          label: 'In your cart',
                          value: BuyerFormat.kg(inCartKg),
                          valueColor: Colors.orange[800],
                        ),
                    ],
                  ),

                  if (status != CropStatus.ready && unavailable == null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: status.background,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.info_outline, color: status.color, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              crop.hasHarvestDate
                                  ? 'This crop is not harvested yet. Ordering now reserves it for the expected harvest.'
                                  : 'The farmer has not set a harvest date yet. Ordering now reserves the listed stock.',
                              style: TextStyle(color: status.color, fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (unavailable != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    CartProvider.unavailableReason(crop) ?? unavailable,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.red[700], fontSize: 12.5),
                  ),
                ),
              ElevatedButton(
                onPressed: unavailable != null ? null : () => showAddToCartSheet(context, crop),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  disabledBackgroundColor: Colors.grey[300],
                  minimumSize: const Size(double.infinity, 50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(
                  unavailable != null
                      ? unavailable.toUpperCase()
                      : (inCartKg > 0
                          ? 'IN CART: ${BuyerFormat.kg(inCartKg)} • CHANGE'
                          : (status.isPreOrder ? 'PRE-ORDER' : 'ADD TO CART')),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: unavailable != null ? Colors.grey[600] : Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final List<Widget> children;
  const _Section({required this.title, required this.children, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F9FA),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
              ?trailing,
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;
  const _DetailRow({required this.icon, required this.label, required this.value, this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Colors.grey[600]),
          const SizedBox(width: 10),
          SizedBox(width: 120, child: Text(label, style: TextStyle(color: Colors.grey[700]))),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(fontWeight: FontWeight.w600, color: valueColor ?? Colors.black87),
            ),
          ),
        ],
      ),
    );
  }
}
