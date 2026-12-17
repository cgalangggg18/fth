import 'dart:async' show Timer;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:provider/provider.dart';
import 'package:farmm/services/crop_service.dart';
import 'package:farmm/providers/cart_provider.dart';
import 'package:farmm/utils/crop_status.dart';
import 'package:farmm/utils/delivery_estimate.dart' show SeenListings;
import '../../services/auth_service.dart';
import '../../services/buyer_saved_farmers.dart';
import '../../services/notification_service.dart';
import '../../widgets/notification_bell_button.dart' show showNewAlertsSnackBar;
import 'add_to_cart_sheet.dart';
import 'browse_filters.dart';
import 'buyer_farmers_tab.dart';
import 'buyer_messages.dart';
import 'buyer_order_notifications.dart';
import 'buyer_session.dart';
import 'cart_screen.dart';
import 'crop_details_screen.dart';
import 'harvest_alerts.dart';
import 'listing_names.dart';
import 'marketplace_widgets.dart';
import 'order_tracking_screen.dart';
import '../settings_screen.dart';

class BuyerDashboardScreen extends StatefulWidget {
  const BuyerDashboardScreen({super.key});

  @override
  State<BuyerDashboardScreen> createState() => _BuyerDashboardScreenState();
}

class _BuyerDashboardScreenState extends State<BuyerDashboardScreen> with WidgetsBindingObserver {
  int _selectedIndex = 0;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  /// One feed of farmer listings shared by the Browse and Farmers tabs.
  late Future<List<CropData>> _listingsFuture;

  /// Coming back to the app reloads the listings when they are older than
  /// this, so prices and "Notify me when ready" alerts stay current.
  static const Duration _reloadAfter = Duration(minutes: 5);

  /// When the listings last started loading.
  DateTime _loadStartedAt = DateTime.now();

  /// Counts the loads, so a background reload that ends after a newer load
  /// (e.g. pull to refresh) doesn't replace its result.
  int _loadCount = 0;

  /// Loads started here that haven't finished yet.
  int _pendingLoads = 0;

  /// How long the "Press back again to exit" note waits for the second press.
  static const Duration _exitWindow = Duration(seconds: 2);

  /// Runs while a second Back press would close the app.
  Timer? _exitTimer;

  @override
  void initState() {
    super.initState();
    // Crops this account asked to hear about ("Notify me when ready").
    HarvestAlerts.instance.attach(buyerAccountId());
    // Keeps every listing the feed shows, so an order that bought the last
    // kg (and left the feed) is still named and estimated correctly.
    SeenListings.startListening();
    // The cart this account left on the phone (its lines come back after
    // the listings load, see _restoreSavedCart).
    Provider.of<CartProvider>(context, listen: false).attach(buyerAccountId());
    _listingsFuture = _loadListings();
    SavedFarmers.instance.attach(buyerAccountId()); // saved farmers of this account (safe to repeat)
    BuyerSession.requestedTab.addListener(_onTabRequested);
    CropService.marketplaceFeedVersion.addListener(_onFeedReloadedElsewhere);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _exitTimer?.cancel();
    CropService.marketplaceFeedVersion.removeListener(_onFeedReloadedElsewhere);
    WidgetsBinding.instance.removeObserver(this);
    BuyerSession.requestedTab.removeListener(_onTabRequested);
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !AuthService.isAuthenticated) return;
    if (DateTime.now().difference(_loadStartedAt) >= _reloadAfter) _reloadInBackground();
  }

  void _onTabRequested() {
    final tab = BuyerSession.requestedTab.value;
    if (tab == null || !mounted) return;
    BuyerSession.requestedTab.value = null;
    if (tab >= 0 && tab < BuyerSession.tabCount) setState(() => _selectedIndex = tab);
  }

  /// Android Back on the dashboard: another tab goes back to Browse first.
  /// On Browse, the first press shows "Press back again to exit" and a
  /// second press within 2 seconds closes the app.
  void _onBackPressed() {
    // Logging out already leaves the dashboard; Back must not close the app
    // halfway through it.
    if (BuyerSession.isLoggingOut) return;
    if (_selectedIndex != BuyerSession.browseTab) {
      _exitTimer?.cancel();
      setState(() => _selectedIndex = BuyerSession.browseTab);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    if (_exitTimer?.isActive ?? false) {
      _exitTimer!.cancel();
      messenger.hideCurrentSnackBar();
      final navigator = Navigator.of(context);
      // The dashboard is normally the first screen (after logging in).
      if (navigator.canPop()) {
        navigator.pop();
      } else {
        SystemNavigator.pop();
      }
      return;
    }
    _exitTimer = Timer(_exitWindow, () {});
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Press back again to exit'),
        duration: _exitWindow,
        behavior: SnackBarBehavior.floating,
      ));
  }

  /// Loads the feed, refreshes cart lines with the latest price/stock and
  /// tells the buyer about watched crops that are ready now.
  Future<List<CropData>> _loadListings() {
    _loadCount++;
    _pendingLoads++;
    _loadStartedAt = DateTime.now();
    final future = CropService.loadMarketplaceListings();
    future.whenComplete(() => _pendingLoads--).ignore();
    future.then((listings) {
      if (!mounted) return;
      Provider.of<CartProvider>(context, listen: false).syncWithListings(listings);
      _restoreSavedCart(listings);
      _deliverHarvestAlerts(listings);
    }, onError: (_) {
      // Shown by the tabs' error state.
    });
    return future;
  }

  /// Another screen (farmer profile, Buy again, a harvest alert) reloaded the
  /// listings: show the same prices and stock on Browse and Farmers, so a
  /// card never disagrees with the crop page or the cart.
  void _onFeedReloadedElsewhere() {
    // A load started here shows its own result when it finishes.
    if (!mounted || _pendingLoads > 0) return;
    final listings = List<CropData>.of(CropService.lastMarketplaceListings);
    _loadStartedAt = DateTime.now();
    Provider.of<CartProvider>(context, listen: false).syncWithListings(listings);
    _restoreSavedCart(listings);
    _deliverHarvestAlerts(listings);
    setState(() {
      // Already complete, so the tabs show it without a loading spinner.
      _listingsFuture = SynchronousFuture<List<CropData>>(listings);
    });
  }

  /// Puts the cart saved on the phone back (once, after the first listings
  /// arrive) and tells the buyer when a saved crop is no longer for sale.
  Future<void> _restoreSavedCart(List<CropData> listings) async {
    final cart = Provider.of<CartProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final dropped = await cart.restoreSaved(listings);
    if (dropped.isEmpty || !mounted) return;
    final what = dropped.length == 1 ? dropped.first : '${dropped.length} crops';
    messenger.showSnackBar(SnackBar(
      content: Text('$what from your saved cart ${dropped.length == 1 ? 'is' : 'are'} no longer available and '
          '${dropped.length == 1 ? 'was' : 'were'} removed.'),
      behavior: SnackBarBehavior.floating,
    ));
  }

  /// Turns watched crops that are ready now into buyer notifications.
  Future<void> _deliverHarvestAlerts(List<CropData> listings) async {
    final events = await HarvestAlerts.instance.checkListingsWhenLoaded(listings);
    if (events.isEmpty) return;
    final fresh = await NotificationService.buyer.addBuyerAlerts(
      buyerAccountId(),
      [for (final e in events) e.toNotification()],
    );
    if (!mounted) return;
    showNewAlertsSnackBar(
      context,
      fresh,
      service: NotificationService.buyer,
      palette: buyerNotificationPalette,
      onOpen: (alert) => openBuyerOrderAlert(context, alert),
    );
  }

  Future<void> _refreshListings() async {
    final future = _loadListings();
    // A block body: an arrow would return the Future to setState, which
    // throws in debug builds before the tabs get the new listings.
    setState(() {
      _listingsFuture = future;
    });
    try {
      await future;
    } catch (_) {
      // Shown by the tabs' error state.
    }
  }

  /// Reloads the listings without the loading screen: the tabs keep showing
  /// the current listings until the new ones arrive, and keep them if the
  /// reload fails.
  Future<void> _reloadInBackground() async {
    final future = _loadListings();
    final load = _loadCount;
    try {
      final listings = await future;
      if (!mounted || load != _loadCount) return;
      setState(() {
        // Already complete, so the tabs show it without a loading spinner.
        _listingsFuture = SynchronousFuture<List<CropData>>(listings);
      });
    } catch (_) {
      // Keep what is on screen; pull to refresh shows the error.
    }
  }

  @override
  Widget build(BuildContext context) {
    // In the order of BuyerSession.browseTab, farmersTab, messagesTab and
    // ordersTab.
    final List<Widget> tabs = [
      BrowseCropsTab(
        searchQuery: _searchQuery,
        listingsFuture: _listingsFuture,
        onRefresh: _refreshListings,
      ),
      BuyerFarmersTab(
        listingsFuture: _listingsFuture,
        onRefresh: _refreshListings,
      ),
      BuyerMessagesTab(active: _selectedIndex == BuyerSession.messagesTab),
      OrderTrackingScreen(active: _selectedIndex == BuyerSession.ordersTab),
    ];

    const navItems = <BottomNavigationBarItem>[
      BottomNavigationBarItem(icon: Icon(Icons.search), label: 'Browse'),
      BottomNavigationBarItem(icon: Icon(Icons.groups_outlined), activeIcon: Icon(Icons.groups), label: 'Farmers'),
      BottomNavigationBarItem(
        icon: BuyerMessagesNavIcon(),
        activeIcon: BuyerMessagesNavIcon(selected: true),
        label: 'Messages',
      ),
      BottomNavigationBarItem(icon: Icon(Icons.shopping_bag), label: 'Orders'),
    ];

    // Back never closes the app by accident (see _onBackPressed).
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBackPressed();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF8F9FA),
        // The other tabs have their own app bars.
        appBar: _selectedIndex == BuyerSession.browseTab ? _buildAppBar() : null,
        // Loads orders on open, on resume and every 60 s for notifications,
        // and checks for new messages every 45 s.
        body: BuyerOrderWatcher(
          child: BuyerMessagesWatcher(
            // Closes any screen on top (a crop page, the cart, a chat) first,
            // so the buyer really sees the Messages tab.
            onOpenInbox: () {
              if (mounted) BuyerSession.showDashboardTab(context, BuyerSession.messagesTab);
            },
            // Keeps every tab alive, so each one keeps its scroll, search
            // and filters when the buyer switches tabs or comes back.
            child: IndexedStack(
              index: _selectedIndex,
              children: tabs,
            ),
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
                  // The tooltip is also what a screen reader says.
                  Consumer<CartProvider>(
                    builder: (context, cart, _) => IconButton(
                      tooltip: cart.itemCount == 0
                          ? 'Cart (empty)'
                          : 'Cart (${cart.itemCount} ${cart.itemCount == 1 ? 'item' : 'items'})',
                      icon: const Icon(Icons.shopping_cart_outlined, color: Colors.orange),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (context) => const CartScreen()),
                        );
                      },
                    ),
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
      // The cart button's tooltip already says the count, and taps on the
      // badge go through to the button.
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: Colors.red,
              borderRadius: BorderRadius.circular(10),
            ),
            constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
            child: Text(
              '${cart.itemCount}',
              style: const TextStyle(color: Colors.white, fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ),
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
  /// On sale / Pre-order, location, price, stock and sort.
  BrowseFilters _filters = const BrowseFilters();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<CropData>>(
      future: widget.listingsFuture,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState == ConnectionState.waiting;
        final all = snapshot.data ?? const <CropData>[];

        return Column(
          children: [
            BrowseControls(
              filters: _filters,
              listings: all,
              query: widget.searchQuery,
              enabled: !loading && !snapshot.hasError,
              onChanged: (filters) => setState(() => _filters = filters),
            ),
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

    final crops = _filters.apply(all, query: widget.searchQuery);
    final bestIds = bestPriceListingIds(all);

    if (crops.isEmpty) {
      return MarketplaceMessage(
        icon: Icons.search_off,
        title: 'No matching crops',
        message: _filters.isDefault ? 'Try a different search.' : 'Try a different search, or reset the filters.',
        action: _filters.isDefault
            ? null
            : TextButton(
                onPressed: () => setState(() => _filters = const BrowseFilters()),
                child: const Text('Reset filters', style: TextStyle(color: BuyerColors.orange)),
              ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) => GridView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(_gridPadding),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisExtent: CropCard.heightFor(
            width: (constraints.maxWidth - 2 * _gridPadding - _gridSpacing) / 2,
            textScaler: MediaQuery.textScalerOf(context),
          ),
          crossAxisSpacing: _gridSpacing,
          mainAxisSpacing: _gridSpacing,
        ),
        itemCount: crops.length,
        itemBuilder: (context, index) => CropCard(
          crop: crops[index],
          bestPrice: bestIds.contains(crops[index].listingId),
        ),
      ),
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
}

class CropCard extends StatelessWidget {
  final CropData crop;

  /// Shows the "Best price" badge (cheapest listing of this crop type).
  final bool bestPrice;

  const CropCard({super.key, required this.crop, this.bestPrice = false});

  /// Card height for a grid cell [width] wide: the photo grows with the
  /// width, and the text below grows with the text size, so the card never
  /// overflows at large text (the app's font size times the phone's own).
  static double heightFor({required double width, required TextScaler textScaler}) {
    // Height of one line of text: Roboto takes about 1.4 times the font
    // size (measured), plus a little spare.
    double line(double fontSize) => 1.45 * textScaler.scale(fontSize);
    final photo = (width * 0.8).clamp(96.0, 240.0);
    final text = 18 + // padding
        line(15) + // crop type
        line(12) + // listing title
        4 + 4 * (2 + line(12)) + // farmer, location, stock, harvest
        6 +
        (line(14) > 48 ? line(14) : 48) + // price and cart button (48 px to tap)
        4; // spare
    return photo + text;
  }

  @override
  Widget build(BuildContext context) {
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
                    // On sale / Pre-order (with the harvest date when known).
                    Positioned(top: 8, left: 8, right: 8, child: _PhotoBadge(SaleStatusBadge(crop: crop))),
                    if (unavailable != null)
                      Positioned(bottom: 8, left: 8, right: 8, child: _PhotoBadge(UnavailableBadge(label: unavailable))),
                    if (bestPrice && unavailable == null)
                      // Shortens its own text when the card is narrow.
                      const Positioned(
                        bottom: 8,
                        left: 8,
                        right: 8,
                        child: Align(alignment: Alignment.centerLeft, child: BestPriceBadge()),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Crop type ("Onion"), then the farmer's listing title ("White").
                  Text(
                    crop.buyerTitle,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Stock: ${crop.stockQuantity} ${crop.unit}',
                    style: TextStyle(color: Colors.grey[600], fontSize: 12),
                  ),
                  _InfoLine(icon: Icons.place_outlined, text: crop.farmLocation ?? 'Location not shared yet'),
                  _InfoLine(
                    icon: Icons.inventory_2_outlined,
                    text: stockText,
                    color: unavailable != null ? Colors.red[700] : null,
                  ),
                  _InfoLine(
                    icon: Icons.event_outlined,
                    text: harvestText,
                    color: preOrder ? SaleStatusBadge.preOrderText : null,
                  ),
                  const SizedBox(height: 6),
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
                      Flexible(
                        // Shrinks to fit at large text instead of cutting
                        // the price off.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            BuyerFormat.pricePerKg(crop.price),
                            maxLines: 1,
                            style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ),
                      ),
                      Tooltip(
                        message: unavailable ??
                            (inCartKg > 0 ? 'In cart: ${BuyerFormat.kg(inCartKg)}' : 'Add to cart'),
                        child: InkResponse(
                          onTap: () => showAddToCartSheet(context, crop),
                          radius: 24,
                          // A 48 px area to tap; the circle keeps its size.
                          child: SizedBox(
                            width: 48,
                            height: 48,
                            child: Center(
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

/// A badge on the card photo: left-aligned, and shrunk to fit the card's
/// width at large text instead of being cut off.
class _PhotoBadge extends StatelessWidget {
  final Widget child;
  const _PhotoBadge(this.child);

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: child),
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
              style: TextStyle(color: c, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
