import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../services/crop_service.dart';
import '../../providers/cart_provider.dart';
import '../../utils/crop_status.dart';
import 'marketplace_widgets.dart';

class CropDetailsScreen extends StatelessWidget {
  final CropData crop;
  const CropDetailsScreen({super.key, required this.crop});

  @override
  Widget build(BuildContext context) {
    final status = CropStatusResolver.of(crop);
    final days = CropStatusResolver.daysToHarvest(crop);
    final fmt = DateFormat('MMMM d, yyyy');

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 280,
            pinned: true,
            backgroundColor: Colors.white,
            foregroundColor: Colors.black,
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  CropPhoto(crop: crop, iconSize: 96),
                  Positioned(left: 16, bottom: 16, child: CropStatusBadge(status: status, solid: true)),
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
                            '₱${crop.price.toStringAsFixed(2)}',
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.orange),
                          ),
                          Text('per ${crop.unit}', style: TextStyle(color: Colors.grey[600], fontSize: 13)),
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
                      if (crop.hasHarvestDate)
                        _DetailRow(icon: Icons.wb_sunny_outlined, label: 'Harvest period', value: crop.harvestPeriod),
                      _DetailRow(icon: Icons.timeline, label: 'Growth stage', value: crop.hasGrowthStage ? crop.growthStage : 'Not set'),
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
                        value: '${crop.stockQuantity} ${crop.unit}',
                      ),
                      if (crop.batchNumber.isNotEmpty)
                        _DetailRow(icon: Icons.qr_code_2, label: 'Batch number', value: crop.batchNumber),
                    ],
                  ),

                  if (status != CropStatus.ready)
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
                              'This crop is not harvested yet. Ordering now reserves it for the expected harvest.',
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
          child: ElevatedButton(
            onPressed: () {
              Provider.of<CartProvider>(context, listen: false).addItem(crop);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('${crop.name} added to cart')),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              minimumSize: const Size(double.infinity, 50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(
              status == CropStatus.ready ? 'ADD TO CART' : 'PRE-ORDER',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
            ),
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
