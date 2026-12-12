import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/buyer_marketplace_models.dart';
import '../../providers/buyer_marketplace_provider.dart';

class BuyerOrdersTab extends StatefulWidget {
  const BuyerOrdersTab({super.key});

  @override
  State<BuyerOrdersTab> createState() => _BuyerOrdersTabState();
}

class _BuyerOrdersTabState extends State<BuyerOrdersTab> {
  static const Color primaryOrange = Color(0xFFF57C00);
  static const Color lightOrangeBg = Color(0xFFFFF3E0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = Provider.of<BuyerMarketplaceProvider>(context, listen: false);
      provider.loadInitialOrders();
    });
  }

  void _showCancelConfirmDialog(BuyerOrder order) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Cancel Reservation', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        content: Text('Are you sure you want to cancel order ${order.orderId}? This reservation will be released back to available stock.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Keep Order', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade600,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              final provider = Provider.of<BuyerMarketplaceProvider>(context, listen: false);
              final success = await provider.cancelOrder(order.orderId);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(success ? 'Order ${order.orderId} cancelled.' : 'Failed to cancel order.'),
                    backgroundColor: success ? Colors.black87 : Colors.red,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            child: const Text('Cancel Reservation', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<BuyerMarketplaceProvider>(context);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          'Bulk Orders & Reservations',
          style: TextStyle(color: Colors.black87, fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),
      body: RefreshIndicator(
        color: primaryOrange,
        onRefresh: () => provider.loadInitialOrders(),
        child: _buildBody(provider),
      ),
    );
  }

  Widget _buildBody(BuyerMarketplaceProvider provider) {
    if (provider.isLoadingOrders) {
      return const Center(child: CircularProgressIndicator(color: primaryOrange));
    }

    if (provider.ordersError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 48),
              const SizedBox(height: 12),
              Text(
                provider.ordersError!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, color: Colors.black87, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryOrange,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () => provider.loadInitialOrders(),
                icon: const Icon(Icons.refresh, color: Colors.white),
                label: const Text('Retry Loading Orders', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }

    if (provider.orders.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              Icon(Icons.shopping_bag_outlined, color: Colors.grey, size: 56),
              SizedBox(height: 12),
              Text('No Active Bulk Orders', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
              SizedBox(height: 6),
              Text(
                'Your reserved bulk produce orders and delivery statuses will appear here.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Colors.grey),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(20),
      itemCount: provider.orders.length,
      itemBuilder: (context, index) {
        final order = provider.orders[index];
        return _buildOrderCard(order);
      },
    );
  }

  Widget _buildOrderCard(BuyerOrder order) {
    final status = order.reservationStatus.toLowerCase();
    Color statusColor;
    Color statusBg;

    if (status == 'reserved') {
      statusColor = primaryOrange;
      statusBg = lightOrangeBg;
    } else if (status == 'delivered') {
      statusColor = const Color(0xFF2E7D32);
      statusBg = const Color(0xFFE8F5E9);
    } else {
      statusColor = Colors.grey.shade700;
      statusBg = Colors.grey.shade100;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 6, offset: const Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Order #${order.orderId}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.black87),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  order.reservationStatus.toUpperCase(),
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: statusColor, letterSpacing: 0.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          Text(
            order.listingTitle,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${order.quantityKg.toStringAsFixed(2)} kg',
                style: const TextStyle(fontSize: 13, color: Colors.black54),
              ),
              Text(
                '₱${order.totalPrice.toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: primaryOrange),
              ),
            ],
          ),
          const Divider(height: 20),

          Row(
            children: [
              const Icon(Icons.local_shipping_outlined, size: 16, color: Colors.grey),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  order.deliveryCompanyName ?? 'Standard Farm Direct Delivery',
                  style: const TextStyle(fontSize: 11, color: Colors.black87),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (order.deliveryDate != null && order.deliveryDate!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.calendar_today_outlined, size: 14, color: Colors.grey),
                const SizedBox(width: 6),
                Text(
                  'Delivery: ${order.deliveryDate}',
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),

          // Cancel Reservation Button - strictly disabled when reservation_status != "reserved" OR trip_id != null
          SizedBox(
            width: double.infinity,
            height: 40,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                side: BorderSide(
                  color: order.canCancel ? Colors.red.shade400 : Colors.grey.shade300,
                ),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: order.canCancel ? () => _showCancelConfirmDialog(order) : null,
              child: Text(
                order.canCancel ? 'Cancel Reservation' : 'Cancellation Locked',
                style: TextStyle(
                  color: order.canCancel ? Colors.red.shade600 : Colors.grey.shade400,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
