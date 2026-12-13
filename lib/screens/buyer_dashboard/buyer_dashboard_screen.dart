import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:farmm/services/auth_service.dart';
import 'package:farmm/services/crop_service.dart';
import 'package:farmm/providers/cart_provider.dart';
import 'package:farmm/providers/order_provider.dart';
import 'package:farmm/utils/crop_status.dart';
import 'cart_screen.dart';
import 'crop_details_screen.dart';
import 'crop_calendar_tab.dart';
import 'marketplace_widgets.dart';
import 'order_tracking_screen.dart';

class BuyerDashboardScreen extends StatefulWidget {
  const BuyerDashboardScreen({super.key});

  @override
  State<BuyerDashboardScreen> createState() => _BuyerDashboardScreenState();
}

class _BuyerDashboardScreenState extends State<BuyerDashboardScreen> {
  int _selectedIndex = 0;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  /// One feed of farmer listings shared by the Browse and Calendar tabs.
  late Future<List<CropData>> _listingsFuture;

  @override
  void initState() {
    super.initState();
    _listingsFuture = CropService.loadMarketplaceListings();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refreshListings() async {
    final future = CropService.loadMarketplaceListings();
    setState(() => _listingsFuture = future);
    try {
      await future;
    } catch (_) {
      // Shown by the tabs' error state.
    }
  }

  @override
  Widget build(BuildContext context) {
    final ordersProvider = Provider.of<OrderProvider>(context);
    final hasOrders = ordersProvider.orders.isNotEmpty;

    final List<Widget> tabs = [
      BrowseCropsTab(
        searchQuery: _searchQuery,
        listingsFuture: _listingsFuture,
        onRefresh: _refreshListings,
      ),
      CropCalendarTab(
        listingsFuture: _listingsFuture,
        onRefresh: _refreshListings,
      ),
    ];

    if (hasOrders) {
      tabs.add(const OrderTrackingScreen());
    }

    // Ensure _selectedIndex is within bounds if tabs list changes
    if (_selectedIndex >= tabs.length) {
      _selectedIndex = tabs.length - 1;
    }

    final List<BottomNavigationBarItem> navItems = [
      const BottomNavigationBarItem(icon: Icon(Icons.search), label: 'Browse'),
      const BottomNavigationBarItem(icon: Icon(Icons.calendar_month), label: 'Calendar'),
    ];

    if (hasOrders) {
      navItems.add(const BottomNavigationBarItem(icon: Icon(Icons.shopping_bag), label: 'Orders'));
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: _selectedIndex == 0 ? _buildAppBar() : null,
      body: IndexedStack(
        index: _selectedIndex,
        children: tabs,
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (index) => setState(() => _selectedIndex = index),
        selectedItemColor: Colors.orange[700],
        unselectedItemColor: Colors.grey,
        showUnselectedLabels: true,
        type: BottomNavigationBarType.fixed,
        items: navItems,
      ),
    );
  }

  String get _subtitle {
    final user = AuthService.currentUserData;
    final name = (user?['business_name'] ?? user?['company_name'] ?? user?['name'])?.toString().trim();
    return (name != null && name.isNotEmpty) ? name.toUpperCase() : 'FARM-FRESH LISTINGS';
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: Colors.white,
      elevation: 0,
      toolbarHeight: 120,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Fresh Picks',
                      style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 24),
                    ),
                    Text(
                      _subtitle,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.grey, fontSize: 12, letterSpacing: 1.2),
                    ),
                  ],
                ),
              ),
              Stack(
                children: [
                  IconButton(
                    icon: const Icon(Icons.shopping_cart_outlined, color: Colors.orange),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (context) => const CartScreen()),
                      );
                    },
                  ),
                  const _CartBadge(),
                ],
              ),
            ],
          ),
          const SizedBox(height: 15),
          Container(
            height: 45,
            decoration: BoxDecoration(
              color: Colors.grey[100],
              borderRadius: BorderRadius.circular(12),
            ),
            child: TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _searchQuery = value),
              decoration: const InputDecoration(
                hintText: 'Search crops, farmers or locations...',
                prefixIcon: Icon(Icons.search, color: Colors.grey),
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CartBadge extends StatelessWidget {
  const _CartBadge();

  @override
  Widget build(BuildContext context) {
    final cart = Provider.of<CartProvider>(context);
    if (cart.itemCount == 0) return const SizedBox.shrink();
    return Positioned(
      right: 8,
      top: 8,
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: Colors.red,
          borderRadius: BorderRadius.circular(10),
        ),
        constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
        child: Text(
          '${cart.itemCount}',
          style: const TextStyle(color: Colors.white, fontSize: 10),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

class BrowseCropsTab extends StatefulWidget {
  final String searchQuery;
  final Future<List<CropData>> listingsFuture;
  final Future<void> Function() onRefresh;

  const BrowseCropsTab({
    super.key,
    required this.searchQuery,
    required this.listingsFuture,
    required this.onRefresh,
  });

  @override
  State<BrowseCropsTab> createState() => _BrowseCropsTabState();
}

class _BrowseCropsTabState extends State<BrowseCropsTab> {
  /// Null = show all statuses.
  CropStatus? _statusFilter;

  bool _matchesSearch(CropData crop) {
    final query = widget.searchQuery.trim().toLowerCase();
    if (query.isEmpty) return true;
    return [crop.name, crop.batchNumber, crop.farmerName, crop.farmName, crop.farmLocation]
        .whereType<String>()
        .any((field) => field.toLowerCase().contains(query));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<CropData>>(
      future: widget.listingsFuture,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState == ConnectionState.waiting;
        final all = snapshot.data ?? const <CropData>[];

        final counts = <CropStatus, int>{for (final s in CropStatus.values) s: 0};
        for (final crop in all) {
          counts[CropStatusResolver.of(crop)] = counts[CropStatusResolver.of(crop)]! + 1;
        }

        return Column(
          children: [
            _buildStatusFilters(all.length, counts, enabled: !loading && !snapshot.hasError),
            Expanded(
              child: RefreshIndicator(
                color: Colors.orange,
                onRefresh: widget.onRefresh,
                child: _buildBody(context, snapshot, all, loading),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, AsyncSnapshot<List<CropData>> snapshot, List<CropData> all, bool loading) {
    if (loading) return const MarketplaceLoading();
    if (snapshot.hasError) {
      return MarketplaceError(error: snapshot.error, onRetry: widget.onRefresh);
    }
    if (all.isEmpty) {
      return const MarketplaceMessage(
        icon: Icons.eco_outlined,
        title: 'No crops listed yet',
        message: 'Farmers haven\'t listed any crops right now. Pull down to refresh or check back later.',
      );
    }

    final crops = all
        .where((c) => _statusFilter == null || CropStatusResolver.of(c) == _statusFilter)
        .where(_matchesSearch)
        .toList();

    if (crops.isEmpty) {
      return MarketplaceMessage(
        icon: Icons.search_off,
        title: 'No matching crops',
        message: 'Try a different search or status filter.',
        action: TextButton(
          onPressed: () => setState(() => _statusFilter = null),
          child: const Text('Show all crops', style: TextStyle(color: Colors.orange)),
        ),
      );
    }

    return GridView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 0.52,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
      ),
      itemCount: crops.length,
      itemBuilder: (context, index) => CropCard(crop: crops[index]),
    );
  }

  Widget _buildStatusFilters(int total, Map<CropStatus, int> counts, {required bool enabled}) {
    final options = <(CropStatus?, String)>[
      (null, 'All ($total)'),
      (CropStatus.ready, 'Ready (${counts[CropStatus.ready]})'),
      (CropStatus.growing, 'Growing (${counts[CropStatus.growing]})'),
      (CropStatus.upcoming, 'Upcoming (${counts[CropStatus.upcoming]})'),
    ];

    return Container(
      height: 56,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Colors.grey[200]!)),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        children: [
          for (final (status, label) in options)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(enabled ? label : label.split(' (').first),
                selected: _statusFilter == status,
                onSelected: enabled ? (_) => setState(() => _statusFilter = status) : null,
                avatar: status == null
                    ? null
                    : Icon(status.icon, size: 16, color: _statusFilter == status ? Colors.white : status.color),
                selectedColor: status?.color ?? Colors.orange,
                backgroundColor: Colors.grey[100],
                showCheckmark: false,
                labelStyle: TextStyle(
                  color: _statusFilter == status ? Colors.white : Colors.black87,
                  fontWeight: _statusFilter == status ? FontWeight.bold : FontWeight.normal,
                  fontSize: 12,
                ),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
            ),
        ],
      ),
    );
  }
}

class CropCard extends StatelessWidget {
  final CropData crop;
  const CropCard({super.key, required this.crop});

  @override
  Widget build(BuildContext context) {
    final status = CropStatusResolver.of(crop);
    final fmt = DateFormat('MMM d, yyyy');
    final plantedText = crop.hasPlantingDate ? fmt.format(crop.plantingDate) : 'Not set';
    final harvestText = crop.hasHarvestDate ? fmt.format(crop.harvestDate) : 'Not set';

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => CropDetailsScreen(crop: crop)),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(15),
          boxShadow: [
            BoxShadow(color: Colors.grey.withValues(alpha: 0.1), spreadRadius: 1, blurRadius: 5),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
                child: Stack(
                  children: [
                    CropPhoto(crop: crop),
                    Positioned(top: 8, left: 8, child: CropStatusBadge(status: status, solid: true)),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    crop.name,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  _InfoLine(icon: Icons.person_outline, text: 'Farmer: ${crop.farmerName ?? crop.farmName ?? 'Not provided'}'),
                  _InfoLine(icon: Icons.place_outlined, text: 'Location: ${crop.farmLocation ?? 'Not provided'}'),
                  _InfoLine(icon: Icons.grass, text: 'Planted: $plantedText'),
                  _InfoLine(icon: Icons.event_outlined, text: 'Harvest: $harvestText', color: status.color),
                  _InfoLine(icon: Icons.inventory_2_outlined, text: '${crop.stockQuantity} ${crop.unit} available'),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          '₱${crop.price.toStringAsFixed(2)}/${crop.unit}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ),
                      GestureDetector(
                        onTap: () {
                          Provider.of<CartProvider>(context, listen: false).addItem(crop);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('${crop.name} added to cart'),
                              duration: const Duration(seconds: 1),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(color: Colors.orange[100], shape: BoxShape.circle),
                          child: const Icon(Icons.add, color: Colors.orange, size: 20),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color? color;
  const _InfoLine({required this.icon, required this.text, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? Colors.grey[600];
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Icon(icon, size: 13, color: c),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c, fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }
}
