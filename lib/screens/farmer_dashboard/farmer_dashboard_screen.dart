import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/farmer_listing_model.dart';
import '../../providers/farmer_registration_provider.dart';
import '../../services/auth_service.dart';
import '../../services/crop_service.dart';
import '../../services/farmer_service.dart';
import '../../widgets/icon_label_tile.dart';
import '../../widgets/notification_bell_button.dart';
import '../authentication_screen.dart';
import 'farm_form_sheet.dart';
import 'farmer_crop_detail_sheet.dart';
import 'farmer_orders_tab.dart';
import 'farmer_profile_tab.dart';
import 'opex_screen.dart';

class FarmerDashboardScreen extends StatefulWidget {
  const FarmerDashboardScreen({super.key});

  @override
  State<FarmerDashboardScreen> createState() => _FarmerDashboardScreenState();
}

class _FarmerDashboardScreenState extends State<FarmerDashboardScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;

  final Color _primaryGreen = const Color(0xFF4CAF50);
  final Color _darkGreen = const Color(0xFF2E7D32);
  final Color _lightGreenBg = const Color(0xFFE8F5E9);

  bool _isLoadingListings = false;
  List<FarmerListingModel> _farmerListings = [];
  Map<String, dynamic>? _userMap;

  Timer? _notificationTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadDataFromBackend();

    // Periodic 60-second timer to check notifications & unread counts
    _notificationTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      FarmerService().fetchUnreadNotificationCount();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      debugPrint('🔄 App Resumed: Refreshing Farmer Dashboard & Notifications...');
      _loadDataFromBackend();
    }
  }

  Future<void> _loadDataFromBackend() async {
    final userMap = await AuthService().fetchFarmerProfileAndFarm();
    if (userMap != null && mounted) {
      setState(() {
        _userMap = userMap;
      });
    }
    _loadListingsFromBackend();
  }

  Future<void> _loadListingsFromBackend() async {
    if (mounted) setState(() => _isLoadingListings = true);

    final paginated = await FarmerService().fetchFarmerListings(limit: 20);

    if (mounted) {
      setState(() {
        _isLoadingListings = false;
        _farmerListings = paginated.results;
      });
    }

    // Populate mock listings if backend returns empty list during dev
    if (_farmerListings.isEmpty) {
      final saved = CropService.savedCrops;
      if (saved.isNotEmpty) {
        setState(() {
          _farmerListings = saved.map((c) {
            return FarmerListingModel(
              listingId: c.listingId ?? c.id,
              cropId: c.cropId ?? c.id,
              title: c.name,
              cropName: c.name,
              farmName: 'My Farm',
              batchNumber: c.batchNumber,
              pricePerKg: c.price,
              availableStockKg: c.stockQuantity.toDouble(),
              isActive: true,
            );
          }).toList();
        });
      } else {
        setState(() {
          _farmerListings = [
            FarmerListingModel(
              listingId: 'lst_101',
              cropId: 'crop_101',
              title: 'Yellow Corn (Mais)',
              cropName: 'Yellow Corn',
              farmName: 'Green Horizons Farm',
              batchNumber: 'BATCH-881',
              pricePerKg: 24.50,
              availableStockKg: 5000.00,
              isActive: true,
            ),
            FarmerListingModel(
              listingId: 'lst_102',
              cropId: 'crop_102',
              title: 'Native Tomatoes (Kamatis)',
              cropName: 'Tomato',
              farmName: 'Green Horizons Farm',
              batchNumber: 'BATCH-882',
              pricePerKg: 45.00,
              availableStockKg: 0.00, // Sold out test card
              isActive: false,
            ),
          ];
        });
      }
    }
  }

  void _showPublishCropModal() {

    final titleCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final stockCtrl = TextEditingController(text: '500');
    final batchCtrl = TextEditingController(text: 'BATCH-${Random().nextInt(900) + 100}');

    bool isActive = true;
    bool isSubmitting = false;
    String? errorText;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 24,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('PUBLISH CROP TO BUYER MARKETPLACE', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: _darkGreen)),
                    const SizedBox(height: 16),

                    TextField(
                      controller: titleCtrl,
                      decoration: InputDecoration(
                        labelText: 'Listing Title',
                        hintText: 'e.g. Fresh Yellow Corn (Mais)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: priceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: 'Price / kg (₱)',
                              prefixText: '₱ ',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: stockCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: 'Available Stock (kg)',
                              suffixText: 'kg',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    TextField(
                      controller: batchCtrl,
                      decoration: InputDecoration(
                        labelText: 'Batch Number (Optional)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 12),

                    SwitchListTile(
                      activeThumbColor: _primaryGreen,
                      title: const Text('Visible to buyers immediately', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                      value: isActive,
                      onChanged: (val) => setModalState(() => isActive = val),
                    ),
                    const SizedBox(height: 16),

                    if (errorText != null) ...[
                      Text(errorText!, style: const TextStyle(fontSize: 12, color: Colors.red, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 12),
                    ],

                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _primaryGreen,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                final title = titleCtrl.text.trim();
                                final price = double.tryParse(priceCtrl.text.trim());
                                final stock = double.tryParse(stockCtrl.text.trim());

                                if (title.isEmpty) {
                                  setModalState(() => errorText = 'Title is required.');
                                  return;
                                }
                                if (price == null || price < 0) {
                                  setModalState(() => errorText = 'Price per kg must be >= 0.');
                                  return;
                                }
                                if (stock == null || stock < 0) {
                                  setModalState(() => errorText = 'Stock quantity must be >= 0.');
                                  return;
                                }

                                setModalState(() => isSubmitting = true);

                                final res = await FarmerService().publishListing(
                                  title: title,
                                  pricePerKg: price,
                                  isActive: isActive,
                                  batchNumber: batchCtrl.text.trim(),
                                  availableStockKg: stock,
                                );

                                setModalState(() => isSubmitting = false);

                                if (context.mounted) {
                                  Navigator.pop(ctx);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(res.message),
                                      backgroundColor: res.success ? _primaryGreen : Colors.red,
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                  if (res.success) _loadListingsFromBackend();
                                }
                              },
                        child: isSubmitting
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : const Text('Publish Produce Listing', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final farmerProvider = Provider.of<FarmerRegistrationProvider>(context);
    final userData = AuthService.currentUserData ?? {};

    String farmerName = userData['first_name'] != null || userData['last_name'] != null
        ? '${userData['first_name'] ?? userData['firstname'] ?? ''} ${userData['last_name'] ?? userData['lastname'] ?? ''}'.trim()
        : (userData['full_name'] ?? userData['name'] ?? userData['username'] ?? farmerProvider.model.fullName).toString().trim();

    if (farmerName.isEmpty) farmerName = 'Farmer';

    return Scaffold(
      backgroundColor: const Color(0xFFF9FBF9),
      body: SafeArea(
        child: IndexedStack(
          index: _currentIndex,
          children: [
            _buildHomeTab(farmerName),
            const FarmerOrdersTab(),
            FarmerProfileTab(
              initialUser: userData.isNotEmpty ? userData : _userMap,
              onFarmsChanged: () => _loadDataFromBackend(),
              onLogout: () {
                AuthService.isAuthenticated = false;
                AuthService.currentUserData = null;
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (context) => const AuthenticationScreen()),
                  (route) => false,
                );
              },
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showPublishCropModal,
        backgroundColor: _primaryGreen,
        elevation: 4,
        shape: const CircleBorder(),
        child: const Icon(Icons.add, size: 30, color: Colors.white),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: BottomAppBar(
        shape: const CircularNotchedRectangle(),
        notchMargin: 8.0,
        color: Colors.white,
        elevation: 12,
        child: SizedBox(
          height: 60,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildNavItem(0, Icons.home_rounded, 'HOME'),
              _buildNavItem(1, Icons.shopping_bag_rounded, 'ORDERS'),
              const SizedBox(width: 48), // Gap for central FAB
              _buildNavItem(2, Icons.person_rounded, 'PROFILE'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label) {
    bool isSelected = _currentIndex == index;
    return InkWell(
      onTap: () => setState(() => _currentIndex = index),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 4.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: isSelected ? _primaryGreen : Colors.grey.shade400,
              size: 24,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? _primaryGreen : Colors.grey.shade400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- TAB 1: HOME DASHBOARD ---
  Widget _buildHomeTab(String farmerName) {
    return RefreshIndicator(
      color: _primaryGreen,
      onRefresh: _loadDataFromBackend,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. TOP HEADER BAR WITH NOTIFICATION BELL
            Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: _primaryGreen.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                    border: Border.all(color: _primaryGreen, width: 2),
                  ),
                  child: const ClipOval(
                    child: Icon(Icons.person, color: Color(0xFF2E7D32), size: 32),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hello, $farmerName!',
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black87),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: _lightGreenBg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'PREMIUM FARMER',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _darkGreen, letterSpacing: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
                const NotificationBellButton(),
              ],
            ),
            const SizedBox(height: 20),

            // 2. METRIC SUMMARY CARDS
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (context) => const OpexScreen()),
                      );
                    },
                    child: _buildMetricCard(
                      title: 'EST. NET PROFIT',
                      value: '₱${_farmerListings.fold(0.0, (sum, item) => sum + (item.availableStockKg * item.pricePerKg)).toStringAsFixed(0)}',
                      badgeText: 'Net Estimate',
                      badgeColor: _primaryGreen,
                      badgeBg: _lightGreenBg,
                      valueColor: _primaryGreen,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: _buildMetricCard(
                    title: 'ACTIVE CROPS',
                    value: '${_farmerListings.length}',
                    badgeText: '${_farmerListings.where((l) => l.isActive).length} visible to buyers',
                    badgeColor: Colors.orange.shade800,
                    badgeBg: Colors.orange.shade50,
                    valueColor: Colors.deepOrange,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // 3. QUICK SHORTCUTS
            const Text('QUICK SHORTCUTS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 0.8)),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  SizedBox(
                    width: 86,
                    child: IconLabelTile(
                      label: 'Add Crop',
                      icon: Icons.add_circle_outline,
                      onTap: _showPublishCropModal,
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 86,
                    child: IconLabelTile(
                      label: 'Add Farm',
                      icon: Icons.landscape_outlined,
                      onTap: () async {
                        final added = await showFarmFormSheet(context: context);
                        if (added && mounted) _loadDataFromBackend();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 86,
                    child: IconLabelTile(
                      label: 'Harvest',
                      icon: Icons.event_available_outlined,
                      onTap: () => setState(() => _currentIndex = 1),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // 4. MY PUBLISHED CROPS SECTION
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('My Crops & Listings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black87)),
                TextButton.icon(
                  onPressed: _showPublishCropModal,
                  icon: Icon(Icons.add_circle, color: _primaryGreen, size: 18),
                  label: Text('PUBLISH', style: TextStyle(color: _primaryGreen, fontWeight: FontWeight.bold, fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (_isLoadingListings) ...[
              Center(child: CircularProgressIndicator(color: _primaryGreen)),
            ] else if (_farmerListings.isEmpty) ...[
              _buildEmptyCropsState(),
            ] else ...[
              Column(
                children: _farmerListings.map((item) => _buildCropListingCard(item)).toList(),
              ),
            ],
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyCropsState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: _lightGreenBg, shape: BoxShape.circle),
            child: Icon(Icons.eco_rounded, size: 40, color: _primaryGreen),
          ),
          const SizedBox(height: 16),
          const Text('No Published Produce Listings', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87)),
          const SizedBox(height: 8),
          const Text('Publish your crop harvests to make them visible to commercial buyers in the marketplace.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.grey)),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: _showPublishCropModal,
            icon: const Icon(Icons.add, size: 20, color: Colors.white),
            label: const Text('Publish Produce Listing', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: _primaryGreen,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCropListingCard(FarmerListingModel item) {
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
      child: InkWell(
        onTap: () {
          showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
            builder: (ctx) => FarmerCropDetailSheet(
              listing: item,
              onRefreshNeeded: _loadListingsFromBackend,
            ),
          );
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(color: _lightGreenBg, borderRadius: BorderRadius.circular(12)),
                  child: Center(child: Text(item.cropEmoji, style: const TextStyle(fontSize: 28))),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.black87),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (item.isSoldOut)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(color: Colors.red.shade100, borderRadius: BorderRadius.circular(6)),
                              child: const Text('Sold out', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.red)),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${item.farmName} • ${item.availableStockKg.toStringAsFixed(0)} kg available',
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('₱${item.pricePerKg.toStringAsFixed(2)}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: _primaryGreen)),
                    const Text('/ kg', style: TextStyle(fontSize: 10, color: Colors.grey)),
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
                    Icon(item.isActive ? Icons.visibility : Icons.visibility_off, size: 16, color: item.isActive ? _primaryGreen : Colors.grey),
                    const SizedBox(width: 4),
                    Text(item.isActive ? 'Visible to buyers' : 'Hidden from buyers', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: item.isActive ? _darkGreen : Colors.grey)),
                  ],
                ),
                Text('Tap to Manage & Growth Photos →', style: TextStyle(fontSize: 11, color: _primaryGreen, fontWeight: FontWeight.bold)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required String badgeText,
    required Color badgeColor,
    required Color badgeBg,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 0.8)),
          const SizedBox(height: 8),
          Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: valueColor)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(8)),
            child: Text(badgeText, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: badgeColor)),
          ),
        ],
      ),
    );
  }
}
