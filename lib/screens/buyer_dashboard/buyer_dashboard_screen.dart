import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:farmm/services/crop_service.dart';
import 'package:farmm/providers/cart_provider.dart';
import 'package:farmm/providers/order_provider.dart';
import 'cart_screen.dart';
import 'crop_details_screen.dart';
import 'crop_calendar_tab.dart';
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

  @override
  Widget build(BuildContext context) {
    final ordersProvider = Provider.of<OrderProvider>(context);
    final hasOrders = ordersProvider.orders.isNotEmpty;

    final List<Widget> tabs = [
      BrowseCropsTab(searchQuery: _searchQuery),
      const CropCalendarTab(),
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
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Fresh Picks',
                    style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                      fontSize: 24,
                    ),
                  ),
                  Text(
                    'THE GOURMET GRILL',
                    style: TextStyle(
                      color: Colors.grey,
                      fontSize: 12,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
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
                  PositionDetector(),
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
                hintText: 'Search for crops or farmers...',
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

class PositionDetector extends StatelessWidget {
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
  const BrowseCropsTab({super.key, required this.searchQuery});

  @override
  State<BrowseCropsTab> createState() => _BrowseCropsTabState();
}

class _BrowseCropsTabState extends State<BrowseCropsTab> {
  late Future<List<CropData>> _cropsFuture;
  late Future<List<String>> _categoriesFuture;
  String _selectedCategory = 'ALL PRODUCE';

  @override
  void initState() {
    super.initState();
    _cropsFuture = CropService.loadCrops();
    _categoriesFuture = CropService.fetchCropTypes();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildCategories(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              setState(() {
                _cropsFuture = CropService.loadCrops();
                _categoriesFuture = CropService.fetchCropTypes();
              });
            },
            child: FutureBuilder<List<CropData>>(
              future: _cropsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(child: Text('Error loading crops: ${snapshot.error}'));
                }
                var crops = snapshot.data ?? [];
                
                // Category filtering
                if (_selectedCategory != 'ALL PRODUCE') {
                  crops = crops.where((crop) => 
                    crop.name.toLowerCase().contains(_selectedCategory.toLowerCase())
                  ).toList();
                }

                // Search filtering
                if (widget.searchQuery.isNotEmpty) {
                  final query = widget.searchQuery.toLowerCase();
                  crops = crops.where((crop) => 
                    crop.name.toLowerCase().contains(query) ||
                    crop.batchNumber.toLowerCase().contains(query)
                  ).toList();
                }

                if (crops.isEmpty) {
                  return ListView( // To allow RefreshIndicator to work on empty list
                    children: [
                      SizedBox(height: MediaQuery.of(context).size.height * 0.3),
                      const Center(child: Text('No crops found matching your criteria.')),
                    ],
                  );
                }

                return GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 0.75,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                  ),
                  itemCount: crops.length,
                  itemBuilder: (context, index) {
                    return CropCard(crop: crops[index]);
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCategories() {
    return FutureBuilder<List<String>>(
      future: _categoriesFuture,
      builder: (context, snapshot) {
        final List<String> categories = ['ALL PRODUCE'];
        if (snapshot.hasData) {
          // Take top categories to avoid too many chips
          categories.addAll(snapshot.data!.take(10));
        }

        return Container(
          height: 60,
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: Colors.grey[200]!)),
          ),
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            itemCount: categories.length,
            itemBuilder: (context, index) {
              final cat = categories[index].toUpperCase();
              final isSelected = _selectedCategory == cat;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(cat),
                  selected: isSelected,
                  onSelected: (selected) {
                    setState(() => _selectedCategory = cat);
                  },
                  selectedColor: Colors.orange,
                  backgroundColor: Colors.grey[100],
                  labelStyle: TextStyle(
                    color: isSelected ? Colors.white : Colors.black87,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    fontSize: 12,
                  ),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  elevation: isSelected ? 2 : 0,
                  pressElevation: 4,
                ),
              );
            },
          ),
        );
      },
    );
  }
<<<<<<< HEAD
=======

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
>>>>>>> b93d4052e20413829feb199b62bf39a1987d9f35
}

class CropCard extends StatelessWidget {
  final CropData crop;
  const CropCard({super.key, required this.crop});

  @override
  Widget build(BuildContext context) {
<<<<<<< HEAD
=======
    final status = CropStatusResolver.of(crop);
    final fmt = DateFormat('MMM d, yyyy');
    final plantedText = crop.hasPlantingDate ? fmt.format(crop.plantingDate) : 'Not set';
    final harvestText = crop.hasHarvestDate ? fmt.format(crop.harvestDate) : 'Not set';

>>>>>>> b93d4052e20413829feb199b62bf39a1987d9f35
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
            BoxShadow(
              color: Colors.grey.withOpacity(0.1),
              spreadRadius: 1,
              blurRadius: 5,
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
                child: Image.network(
                  'https://loremflickr.com/320/240/${crop.name.replaceAll(' ', ',')}',
                  fit: BoxFit.cover,
                  width: double.infinity,
                  errorBuilder: (context, error, stackTrace) => Container(
                    color: Colors.grey[200],
                    child: const Icon(Icons.eco, color: Colors.green, size: 40),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    crop.name,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
<<<<<<< HEAD
                  Text(
                    'Stock: ${crop.stockQuantity} ${crop.unit}',
                    style: TextStyle(color: Colors.grey[600], fontSize: 12),
                  ),
                  const SizedBox(height: 8),
=======
                  const SizedBox(height: 4),
                  _InfoLine(icon: Icons.person_outline, text: 'Farmer: ${crop.farmerName ?? crop.farmName ?? 'Not provided'}'),
                  _InfoLine(icon: Icons.place_outlined, text: 'Location: ${crop.farmLocation ?? 'Not provided'}'),
                  _InfoLine(icon: Icons.grass, text: 'Planted: $plantedText'),
                  _InfoLine(icon: Icons.event_outlined, text: 'Harvest: $harvestText', color: status.color),
                  _InfoLine(icon: Icons.inventory_2_outlined, text: '${crop.stockQuantity} ${crop.unit} available'),
                  const SizedBox(height: 6),
>>>>>>> b93d4052e20413829feb199b62bf39a1987d9f35
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '₱${crop.price.toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: Colors.orange,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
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
                          decoration: BoxDecoration(
                            color: Colors.orange[100],
                            shape: BoxShape.circle,
                          ),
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
