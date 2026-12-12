import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/buyer_marketplace_models.dart';
import '../../providers/buyer_marketplace_provider.dart';
import '../../services/auth_service.dart';
import '../../services/buyer_api_client.dart';
import '../../widgets/buyer_marketplace_skeletons.dart';
import '../../widgets/notification_bell_button.dart';
import '../authentication_screen.dart';
import '../notifications_screen.dart';
import '../settings_screen.dart';
import 'buyer_listing_detail_screen.dart';
import 'buyer_orders_tab.dart';

class BuyerDashboardScreen extends StatefulWidget {
  const BuyerDashboardScreen({super.key});

  @override
  State<BuyerDashboardScreen> createState() => _BuyerDashboardScreenState();
}

class _BuyerDashboardScreenState extends State<BuyerDashboardScreen> {
  int _currentIndex = 0;

  static const Color primaryOrange = Color(0xFFF57C00);
  static const Color darkOrange = Color(0xFFE65100);
  static const Color lightOrangeBg = Color(0xFFFFF3E0);

  final ScrollController _scrollController = ScrollController();

  final List<String> _categories = [
    'All',
    'Grains 🌾',
    'Vegetables 🍅',
    'Fruits 🍌',
    'Root Crops 🥔',
    'Spices 🧄',
  ];

  @override
  void initState() {
    super.initState();
    // Setup global auth expiration listener to return to login
    BuyerApiClient.onAuthExpired = () {
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => const AuthenticationScreen()),
          (route) => false,
        );
      }
    };

    _scrollController.addListener(_onScroll);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = Provider.of<BuyerMarketplaceProvider>(context, listen: false);
      provider.loadInitialListings();
      AuthService().fetchFarmerProfileAndFarm();
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      final provider = Provider.of<BuyerMarketplaceProvider>(context, listen: false);
      if (provider.hasMoreListings && !provider.isMoreLoadingListings) {
        provider.loadMoreListings();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => BuyerMarketplaceProvider(),
      child: Consumer<BuyerMarketplaceProvider>(
        builder: (context, provider, child) {
          final userData = AuthService.currentUserData ?? {};
          final String buyerName = userData['business_name'] ??
              userData['company_name'] ??
              userData['full_name'] ??
              userData['first_name'] ??
              'Commercial Buyer';

          return Scaffold(
            backgroundColor: Colors.white,
            body: SafeArea(
              child: IndexedStack(
                index: _currentIndex,
                children: [
                  _buildMarketplaceTab(provider, buyerName),
                  const BuyerOrdersTab(),
                  _buildFarmsDirectoryTab(),
                  _buildProfileTab(userData, buyerName),
                ],
              ),
            ),
            bottomNavigationBar: BottomNavigationBar(
              currentIndex: _currentIndex,
              selectedItemColor: primaryOrange,
              unselectedItemColor: Colors.grey,
              type: BottomNavigationBarType.fixed,
              onTap: (index) {
                setState(() => _currentIndex = index);
                if (index == 0 && provider.listings.isEmpty) {
                  provider.loadInitialListings();
                } else if (index == 1 && provider.orders.isEmpty) {
                  provider.loadInitialOrders();
                }
              },
              items: const [
                BottomNavigationBarItem(icon: Icon(Icons.storefront), label: 'Marketplace'),
                BottomNavigationBarItem(icon: Icon(Icons.shopping_bag_outlined), label: 'My Orders'),
                BottomNavigationBarItem(icon: Icon(Icons.landscape_outlined), label: 'Farms'),
                BottomNavigationBarItem(icon: Icon(Icons.person_outline), label: 'Profile'),
              ],
            ),
          );
        },
      ),
    );
  }

  // --- TAB 1: BROWSE MARKETPLACE ---
  Widget _buildMarketplaceTab(BuyerMarketplaceProvider provider, String buyerName) {
    final filtered = provider.filteredListings;

    return RefreshIndicator(
      color: primaryOrange,
      onRefresh: () => provider.loadInitialListings(),
      child: SingleChildScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Bar
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: lightOrangeBg,
                    shape: BoxShape.circle,
                    border: Border.all(color: primaryOrange, width: 2),
                  ),
                  child: const Icon(Icons.storefront_outlined, color: primaryOrange, size: 26),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hello, $buyerName!',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: lightOrangeBg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'COMMERCIAL BULK BUYER',
                          style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: darkOrange, letterSpacing: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
                const NotificationBellButton(),
              ],
            ),
            const SizedBox(height: 20),

            // Search Box
            TextField(
              onChanged: (val) => provider.setSearchQuery(val),
              decoration: InputDecoration(
                hintText: 'Search produce by crop name or farm...',
                hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 13),
                prefixIcon: const Icon(Icons.search, color: primaryOrange),
                filled: true,
                fillColor: const Color(0xFFFAFAFA),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Colors.grey.shade300)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Colors.grey.shade300)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: primaryOrange)),
              ),
            ),
            const SizedBox(height: 14),

            // Category & Sort Strip
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _categories.length,
                      separatorBuilder: (context, index) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final cat = _categories[index];
                        final isSelected = provider.selectedCategory == cat;
                        return ChoiceChip(
                          label: Text(
                            cat,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: isSelected ? Colors.white : Colors.black87),
                          ),
                          selected: isSelected,
                          selectedColor: primaryOrange,
                          backgroundColor: const Color(0xFFFAFAFA),
                          onSelected: (_) => provider.setSelectedCategory(cat),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<ListingSortOption>(
                  icon: const Icon(Icons.sort_rounded, color: primaryOrange),
                  onSelected: (option) => provider.setSortOption(option),
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: ListingSortOption.priceAsc, child: Text('Price: Low to High')),
                    PopupMenuItem(value: ListingSortOption.priceDesc, child: Text('Price: High to Low')),
                    PopupMenuItem(value: ListingSortOption.stockDesc, child: Text('Stock: High to Low')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Available Produce', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
                Text('${filtered.length} listings', style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ),
            const SizedBox(height: 12),

            // SKELETONS LOADING STATE
            if (provider.isLoadingListings) ...[
              const BuyerSkeletonCard(),
              const BuyerSkeletonCard(),
              const BuyerSkeletonCard(),
            ] else if (provider.listingsError != null) ...[
              // ERROR STATE WITH RETRY
              Container(
                padding: const EdgeInsets.all(24),
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.red.shade200),
                ),
                child: Column(
                  children: [
                    const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 40),
                    const SizedBox(height: 10),
                    Text(
                      provider.listingsError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13, color: Colors.red, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryOrange,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => provider.loadInitialListings(),
                      icon: const Icon(Icons.refresh, color: Colors.white, size: 18),
                      label: const Text('Retry Loading Marketplace', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
            ] else if (filtered.isEmpty) ...[
              // EMPTY STATE
              Container(
                padding: const EdgeInsets.all(32),
                width: double.infinity,
                decoration: BoxDecoration(color: const Color(0xFFFAFAFA), borderRadius: BorderRadius.circular(16)),
                child: Column(
                  children: const [
                    Icon(Icons.inventory_2_outlined, color: Colors.grey, size: 48),
                    SizedBox(height: 12),
                    Text('No Produce Listings Available', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87)),
                    SizedBox(height: 4),
                    Text('Try searching for another crop name or clear your category filter.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.grey)),
                  ],
                ),
              ),
            ] else ...[
              // LISTINGS CARDS
              Column(
                children: filtered.map((item) => _buildListingCard(item, provider)).toList(),
              ),
              if (provider.isMoreLoadingListings) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16.0),
                  child: Center(child: CircularProgressIndicator(color: primaryOrange, strokeWidth: 2)),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildListingCard(BuyerListing item, BuyerMarketplaceProvider provider) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 8, offset: const Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: lightOrangeBg, borderRadius: BorderRadius.circular(12)),
                child: item.imageUrl != null && item.imageUrl!.isNotEmpty
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          item.imageUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) => Center(child: Text(item.cropEmoji, style: const TextStyle(fontSize: 28))),
                        ),
                      )
                    : Center(child: Text(item.cropEmoji, style: const TextStyle(fontSize: 28))),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.black87),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.farmName,
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('₱${item.pricePerKg.toStringAsFixed(2)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: primaryOrange)),
                  Text('${item.availableStockKg.toStringAsFixed(0)} kg avail', style: const TextStyle(fontSize: 11, color: Colors.black54)),
                ],
              ),
            ],
          ),
          const Divider(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.grass_outlined, size: 16, color: primaryOrange),
                  const SizedBox(width: 4),
                  Text(item.cropName, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.black87)),
                ],
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryOrange,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(125, 36),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  elevation: 0,
                ),
                onPressed: () {
                  provider.selectListing(item);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => BuyerListingDetailScreen(listing: item),
                    ),
                  );
                },
                icon: const Icon(Icons.shopping_bag_outlined, size: 16),
                label: const Text('View & Reserve', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // --- TAB 3: FARMS DIRECTORY ---
  Widget _buildFarmsDirectoryTab() {
    final farms = [
      {
        'name': 'Green Horizons Farm',
        'owner': 'Juan Dela Cruz',
        'location': 'Balucuc, Apalit, Pampanga',
        'size': '4.50 hectares',
        'crops': 'Yellow Corn, Tomatoes, Eggplant',
      },
      {
        'name': 'AgriGrow Central Farm',
        'owner': 'Maria Santos',
        'location': 'San Fernando, Pampanga',
        'size': '8.20 hectares',
        'crops': 'Red Onion, Garlic, Rice',
      },
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Verified Farms Directory', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.black87)),
          const SizedBox(height: 4),
          const Text('Direct farm sourcing from verified local growers in Central Luzon.', style: TextStyle(fontSize: 13, color: Colors.grey)),
          const SizedBox(height: 20),

          Column(
            children: farms.map((farm) {
              return Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(color: const Color(0xFFE8F5E9), borderRadius: BorderRadius.circular(10)),
                          child: const Icon(Icons.landscape, color: Color(0xFF2E7D32)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(farm['name']!, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
                                  ),
                                  const Icon(Icons.verified, color: primaryOrange, size: 16),
                                ],
                              ),
                              Text('Owner: ${farm['owner']}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('📍 ${farm['location']}', style: const TextStyle(fontSize: 12, color: Colors.black87)),
                    Text('📐 Size: ${farm['size']}', style: const TextStyle(fontSize: 12, color: Colors.black87)),
                    Text('🌱 Primary Crops: ${farm['crops']}', style: const TextStyle(fontSize: 12, color: Colors.black87, fontWeight: FontWeight.w600)),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  // --- TAB 4: BUYER PROFILE ---
  Widget _buildProfileTab(Map<String, dynamic> userData, String buyerName) {
    final phone = userData['phone_number'] ?? userData['phonenumber'] ?? userData['phone'] ?? 'N/A';
    final email = userData['email'] ?? 'N/A';
    final username = userData['username'] ?? 'N/A';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: lightOrangeBg,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: primaryOrange,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: const Icon(Icons.business, color: Colors.white, size: 32),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(buyerName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87), maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 4),
                      Text('@$username', style: const TextStyle(fontSize: 13, color: darkOrange, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text('$phone • $email', style: const TextStyle(fontSize: 12, color: Colors.black54), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          const Text('ACCOUNT SETTINGS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 0.8)),
          const SizedBox(height: 10),

          ListTile(
            leading: const Icon(Icons.notifications_none_rounded, color: primaryOrange),
            title: const Text('Notifications & Alerts', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () {
              Navigator.push(context, MaterialPageRoute(builder: (context) => const NotificationsScreen()));
            },
          ),
          const Divider(),

          ListTile(
            leading: const Icon(Icons.text_fields_outlined, color: primaryOrange),
            title: const Text('Font Size & Accessibility', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () {
              Navigator.push(context, MaterialPageRoute(builder: (context) => const SettingsScreen()));
            },
          ),
          const Divider(),

          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade600,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () async {
                final client = BuyerApiClient();
                await client.clearTokens();
                if (mounted) {
                  Navigator.pushAndRemoveUntil(
                    context,
                    MaterialPageRoute(builder: (context) => const AuthenticationScreen()),
                    (route) => false,
                  );
                }
              },
              icon: const Icon(Icons.logout),
              label: const Text('Log Out Account', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }
}
