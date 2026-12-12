import 'package:flutter/material.dart';
import '../../models/farmer_order_model.dart';
import '../../services/farmer_service.dart';
import 'farmer_chat_screen.dart';

class FarmerOrdersTab extends StatefulWidget {
  const FarmerOrdersTab({super.key});

  @override
  State<FarmerOrdersTab> createState() => _FarmerOrdersTabState();
}

class _FarmerOrdersTabState extends State<FarmerOrdersTab> {
  static const Color primaryGreen = Color(0xFF4CAF50);
  static const Color lightGreenBg = Color(0xFFE8F5E9);

  bool _isLoading = false;
  String? _errorMessage;
  List<FarmerOrderModel> _orders = [];

  @override
  void initState() {
    super.initState();
    _loadFarmerOrders();
  }

  Future<void> _loadFarmerOrders() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await FarmerService().fetchFarmerOrders(limit: 20);

    if (mounted) {
      setState(() {
        _isLoading = false;
        _orders = result.results;
      });
    }
  }

  void _showOrderDetailSheet(FarmerOrderModel order) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Order #${order.orderId}',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: lightGreenBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      order.reservationStatus.toUpperCase(),
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: primaryGreen),
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),

              Text(order.cropName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text('Farm: ${order.farmName}', style: const TextStyle(fontSize: 13, color: Colors.grey)),
              const SizedBox(height: 12),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Quantity: ${order.quantityKg.toStringAsFixed(2)} kg', style: const TextStyle(fontSize: 13, color: Colors.black87)),
                  Text('₱${order.totalPayment.toStringAsFixed(2)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: primaryGreen)),
                ],
              ),
              const SizedBox(height: 12),

              Text('Buyer: ${order.buyerName ?? "Commercial Buyer"}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              Text('Delivery Status: ${order.deliveryStatusLabel}', style: const TextStyle(fontSize: 13, color: Colors.black87)),
              if (order.deliveryDate != null && order.deliveryDate!.isNotEmpty)
                Text('Scheduled Delivery: ${order.deliveryDate}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 16),

              // VIEW-ONLY NOTICE
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Row(
                  children: const [
                    Icon(Icons.info_outline, color: Colors.grey, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Orders are reserved directly by buyers. There is no manual accept/reject step required.',
                        style: TextStyle(fontSize: 11, color: Colors.black87, height: 1.3),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // MESSAGE BUYER BUTTON
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => FarmerChatScreen(
                          recipientId: order.buyerId ?? 'buyer_1',
                          recipientName: order.buyerName ?? 'Commercial Buyer',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: const Text('Message Buyer', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          'Buyer Reservations & Orders',
          style: TextStyle(color: Colors.black87, fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),
      body: RefreshIndicator(
        color: primaryGreen,
        onRefresh: _loadFarmerOrders,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: primaryGreen));
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 48),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, color: Colors.black87, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryGreen,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _loadFarmerOrders,
                icon: const Icon(Icons.refresh, color: Colors.white),
                label: const Text('Retry Loading Orders', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }

    if (_orders.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              Icon(Icons.shopping_bag_outlined, color: Colors.grey, size: 56),
              SizedBox(height: 12),
              Text('No Buyer Reservations Yet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
              SizedBox(height: 6),
              Text(
                'When commercial buyers reserve your published produce, orders will appear here automatically.',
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
      itemCount: _orders.length,
      itemBuilder: (context, index) {
        final order = _orders[index];
        return _buildOrderCard(order);
      },
    );
  }

  Widget _buildOrderCard(FarmerOrderModel order) {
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
      child: InkWell(
        onTap: () => _showOrderDetailSheet(order),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Order #${order.orderId}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: lightGreenBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    order.reservationStatus.toUpperCase(),
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: primaryGreen),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            Text(
              order.cropName,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
            ),
            Text('Farm: ${order.farmName}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
            const Divider(height: 20),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('${order.quantityKg.toStringAsFixed(0)} kg', style: const TextStyle(fontSize: 13, color: Colors.black87)),
                Text('₱${order.totalPayment.toStringAsFixed(2)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: primaryGreen)),
              ],
            ),
            const SizedBox(height: 8),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.local_shipping_outlined, size: 14, color: Colors.grey),
                    const SizedBox(width: 4),
                    Text(order.deliveryStatusLabel, style: const TextStyle(fontSize: 11, color: Colors.black87)),
                  ],
                ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => FarmerChatScreen(
                          recipientId: order.buyerId ?? 'buyer_1',
                          recipientName: order.buyerName ?? 'Commercial Buyer',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.chat_bubble_outline, size: 14, color: primaryGreen),
                  label: const Text('Message Buyer', style: TextStyle(fontSize: 11, color: primaryGreen, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
