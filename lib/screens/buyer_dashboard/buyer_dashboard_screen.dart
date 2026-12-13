import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:farmm/services/crop_service.dart';
import 'package:farmm/providers/cart_provider.dart';
import 'package:farmm/utils/crop_status.dart';
import 'add_to_cart_sheet.dart';
import 'buyer_order_notifications.dart';
import 'buyer_session.dart';
import 'cart_screen.dart';
import 'crop_details_screen.dart';
import 'crop_calendar_tab.dart';
import 'marketplace_widgets.dart';
import 'order_tracking_screen.dart';
import '../settings_screen.dart';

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
    _listingsFuture = _loadListings();
    BuyerSession.requestedTab.addListener(_onTabRequested);
  }

  @override
  void dispose() {
    BuyerSession.requestedTab.removeListener(_onTabRequested);
    _searchController.dispose();
    super.dispose();
  }

  void _onTabRequested() {
    final tab = BuyerSession.requestedTab.value;
    if (tab == null || !mounted) return;
    BuyerSession.requestedTab.value = null;
    if (tab >= 0 && tab < 3) setState(() => _selectedIndex = tab);
  }

  /// Loads the feed and refreshes cart lines with the latest price/stock.
  Future<List<CropData>> _loadListings() {
    final future = CropService.loadMarketplaceListings();
    future.then((listings) {
      if (mounted) Provider.of<CartProvider>(context, listen: false).syncWithListings(listings);
    }, onError: (_) {
      // Shown by the tabs' error state.
    });
    return future;
  }

  Future<void> _refreshListings() async {
    final future = _loadListings();
    setState(() => _listingsFuture = future);
    try {
      await future;
    } catch (_) {
      // Shown by the tabs' error state.
    }
  }

  @override
  Widget build(BuildContext context) {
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
      OrderTrackingScreen(active: _selectedIndex == BuyerSession.ordersTab),
    ];

    const navItems = <BottomNavigationBarItem>[
      BottomNavigationBarItem(icon: Icon(Icons.search), label: 'Browse'),
      BottomNavigationBarItem(icon: Icon(Icons.calendar_month), label: 'Calendar'),
      BottomNavigationBarItem(icon: Icon(Icons.shopping_bag), label: 'Orders'),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: _selectedIndex == 0 ? _buildAppBar() : null,
      // Loads orders on open, on resume and every 60 s for notifications.
      body: BuyerOrderWatcher(
        child: IndexedStack(
          index: _selectedIndex,
          children: tabs,
        ),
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
    final name = BuyerSession.businessName();
    return (name != null && name.isNotEmpty) ? name.toUpperCase() : 'FARM-FRESH LISTINGS';
  }

  Widget _buildAccountMenu() {
    final name = BuyerSession.businessName();
    final account = BuyerSession.accountLine();
    return PopupMenuButton<String>(
      tooltip: 'Account',
      icon: const Icon(Icons.account_circle_outlined, color: Colors.orange),
      onSelected: (value) {
        switch (value) {
          case 'orders':
            setState(() => _selectedIndex = BuyerSession.ordersTab);
          case 'text_size':
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const SettingsScreen(forBuyer: true)),
            );
          case 'logout':
            BuyerSession.confirmLogout(context);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          enabled: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name ?? 'Bulk buyer account',
                style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black87),
              ),
              if (account != null) Text(account, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
            ],
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'orders',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.shopping_bag_outlined, color: Colors.orange),
            title: Text('My orders'),
          ),
        ),
        const PopupMenuItem<String>(
          value: 'text_size',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.text_fields, color: Colors.orange),
            title: Text('Font size'),
          ),
        ),
        const PopupMenuItem<String>(
          value: 'logout',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.logout, color: Colors.redAccent),
            title: Text('Log out'),
          ),
        ),
      ],
    );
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
              const BuyerNotificationBell(),
              _buildAccountMenu(),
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
        childAspectRatio: 0.56,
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
      for (final status in CropStatus.values)
        // "Not scheduled" only appears when some listing has no calendar.
        if (status != CropStatus.unscheduled || counts[status]! > 0 || _statusFilter == status)
          (status, '${status.label} (${counts[status]})'),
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
    final harvestText = crop.hasHarvestDate
        ? 'Harvest ${BuyerFormat.date(crop.harvestDate)}'
        : 'Harvest date not set';
    final unavailable = CartProvider.unavailableLabel(crop);
    final inCartKg = Provider.of<CartProvider>(context).quantityFor(crop.listingId);
    final stockText = !crop.hasAvailableKg
        ? 'Stock not set'
        : (crop.availableKg <= 0 ? 'Sold out' : '${BuyerFormat.kg(crop.availableKg)} available');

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
                    if (unavailable != null)
                      Positioned(bottom: 8, left: 8, child: UnavailableBadge(label: unavailable)),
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
                  _InfoLine(
                    icon: crop.farmerVerified ? Icons.verified_outlined : Icons.person_outline,
                    text: crop.farmerName ?? crop.farmName ?? (crop.farmerVerified ? 'Verified farmer' : 'Farmer not shared'),
                    color: crop.farmerVerified && crop.farmerName == null && crop.farmName == null
                        ? const Color(0xFF2E7D32)
                        : null,
                  ),
                  _InfoLine(icon: Icons.place_outlined, text: crop.farmLocation ?? 'Location not shared yet'),
                  _InfoLine(
                    icon: Icons.inventory_2_outlined,
                    text: stockText,
                    color: unavailable != null ? Colors.red[700] : null,
                  ),
                  _InfoLine(icon: Icons.event_outlined, text: harvestText, color: status.color),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          BuyerFormat.pricePerKg(crop.price),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ),
                      Tooltip(
                        message: unavailable ??
                            (inCartKg > 0 ? 'In cart: ${BuyerFormat.kg(inCartKg)}' : 'Add to cart'),
                        child: InkResponse(
                          onTap: () => showAddToCartSheet(context, crop),
                          radius: 22,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: unavailable != null
                                  ? Colors.grey[200]
                                  : (inCartKg > 0 ? Colors.orange : Colors.orange[100]),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              unavailable != null
                                  ? Icons.block
                                  : (inCartKg > 0 ? Icons.shopping_cart : Icons.add),
                              color: unavailable != null
                                  ? Colors.grey
                                  : (inCartKg > 0 ? Colors.white : Colors.orange),
                              size: 20,
                            ),
                          ),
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
