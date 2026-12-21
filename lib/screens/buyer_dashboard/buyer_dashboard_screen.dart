import 'dart:async' show Timer;
import '../../widgets/map_pin_banner.dart';
import '../../services/ratings_service.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import '../../widgets/first_time_guide.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:provider/provider.dart';
import 'package:farmm/services/crop_service.dart';
import 'package:farmm/providers/cart_provider.dart';
import 'package:farmm/utils/crop_status.dart';
import 'package:farmm/utils/delivery_estimate.dart' show SeenListings, orderAwaitsPayment;
import '../../services/auth_service.dart';
import '../../services/buyer_saved_farmers.dart';
import '../../services/buyer_saved_listings.dart';
import 'buyer_blocked_farmers.dart';
import 'crop_watchlist.dart';
import '../../services/notification_service.dart';
import '../../widgets/notification_bell_button.dart' show showNewAlertsSnackBar;
import 'add_to_cart_sheet.dart';
import 'browse_filters.dart';
import 'buyer_farmers_tab.dart';
import 'buyer_messages.dart';
import 'buyer_order_notifications.dart';
import 'buyer_session.dart';
import 'crop_details_screen.dart';
import 'harvest_alerts.dart';
import 'listing_names.dart';
import 'marketplace_widgets.dart';
import 'order_tracking_screen.dart';
import 'buyer_header.dart';
import 'buyer_profile_tab.dart';
import '../../localization/app_phrases.dart';
import '../../providers/order_provider.dart';
import '../../widgets/needs_attention.dart';
import '../../services/phone_alerts.dart';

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
    // Ratings Due: rate or skip first (opens the rating screen when due).
    RatingsDue.check(force: true);
    // Order updates in the phone's notification bar (asks once).
    PhoneAlerts.instance.askPermission();
    // The short guide, the first time this account opens Home here.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FirstTimeGuide.showIfNew(context, GuideRole.buyer);
    });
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
    SavedListings.instance.attach(buyerAccountId()); // saved crops of this account (safe to repeat)
    CropWatchlist.instance.attach(buyerAccountId()); // crops watched by name
    // Listings of farmers this buyer blocked are dropped from every feed.
    CropService.hiddenFarmerIds = BlockedFarmers.ids;
    CropService.knownFarmerNames = BlockedFarmers.farmerNames;
    _blockedIds = BlockedFarmers.ids();
    BuyerMessagesController.instance.addListener(_onInboxChanged);
    BuyerMessagesController.instance.refresh();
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
    BuyerMessagesController.instance.removeListener(_onInboxChanged);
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
        content: TrText('Press back again to exit'),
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

  /// Farmers blocked when the inbox last changed.
  Set<String> _blockedIds = const {};

  /// A block or unblock happened (here, in a chat or on another device):
  /// hide the newly blocked farmers' listings, or reload to show unblocked ones.
  void _onInboxChanged() {
    // Farmer names from the chats replace farm names on the listings.
    CropService.applyKnownFarmerNames();
    final now = BlockedFarmers.ids();
    final before = _blockedIds;
    _blockedIds = now;
    if (!mounted) return;
    if (before.difference(now).isNotEmpty) {
      _reloadInBackground();
    } else if (now.difference(before).isNotEmpty) {
      CropService.applyHiddenFarmers();
    }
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
      content: TrText('$what from your saved cart ${dropped.length == 1 ? 'is' : 'are'} no longer available and '
          '${dropped.length == 1 ? 'was' : 'were'} removed.'),
      behavior: SnackBarBehavior.floating,
    ));
  }

  /// Turns watched crops that are ready now into buyer notifications.
  Future<void> _deliverHarvestAlerts(List<CropData> listings) async {
    final events = await HarvestAlerts.instance.checkListingsWhenLoaded(listings);
    // Crops watched by name (Spend summary & watchlist screen).
    final watched = await CropWatchlist.instance.check(listings);
    if (events.isEmpty && watched.isEmpty) return;
    final fresh = await NotificationService.buyer.addBuyerAlerts(
      buyerAccountId(),
      [for (final e in events) e.toNotification(), ...watched],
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
    // In the order of BuyerSession.browseTab, farmersTab, messagesTab,
    // ordersTab and profileTab.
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
      BuyerProfileTab(onOpenTab: (tab) => setState(() => _selectedIndex = tab)),
    ];

    final navItems = <BottomNavigationBarItem>[
      BottomNavigationBarItem(icon: const Icon(Icons.search), label: context.tr('Browse')),
      BottomNavigationBarItem(icon: const Icon(Icons.groups_outlined), activeIcon: const Icon(Icons.groups), label: context.tr('Farmers')),
      BottomNavigationBarItem(
        icon: BuyerMessagesNavIcon(),
        activeIcon: BuyerMessagesNavIcon(selected: true),
        label: context.tr('Messages'),
      ),
      BottomNavigationBarItem(icon: const Icon(Icons.shopping_bag_outlined), activeIcon: const Icon(Icons.shopping_bag), label: context.tr('Orders')),
      BottomNavigationBarItem(icon: const Icon(Icons.person_outline), activeIcon: const Icon(Icons.person), label: context.tr('Profile')),
    ];

    // Back never closes the app by accident (see _onBackPressed).
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBackPressed();
      },
      child: Scaffold(
        backgroundColor: AppColors.page,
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
          backgroundColor: AppColors.surface,
          selectedItemColor: BuyerColors.orange,
          unselectedItemColor: Colors.grey.shade500,
          selectedFontSize: 12,
          unselectedFontSize: 12,
          selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700),
          showUnselectedLabels: true,
          type: BottomNavigationBarType.fixed,
          items: navItems,
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return buyerAppBar(
      title: 'Fresh Picks',
      // "Good morning, Maria!" and today's date, like the farmer Home.
      titleWidget: BuyerGreeting(
        onAvatarTap: () => setState(() => _selectedIndex = BuyerSession.profileTab),
      ),
      actions: const [BuyerCartButton(), BuyerNotificationBell()],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(60),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            controller: _searchController,
            onChanged: (value) => setState(() => _searchQuery = value),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search crops, farmers or locations...',
              hintStyle: TextStyle(color: Colors.grey.shade500, fontSize: 14),
              prefixIcon: const Icon(Icons.search, color: BuyerColors.orange),
              suffixIcon: _searchQuery.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: Icon(Icons.close, color: AppColors.ink(Colors.grey.shade600), size: 20),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                    ),
              isDense: true,
              filled: true,
              fillColor: AppColors.pale(Colors.grey.shade100),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: BuyerColors.orange),
              ),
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
            // Orders to pay, deliveries nobody chose, unread messages.
            const _BuyerNeedsAttention(),
            // No Delivery quote without the Business's map pin (ticket 48).
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: MapPinBanner(accent: BuyerColors.orange),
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
                child: const TrText('Reset filters', style: TextStyle(color: BuyerColors.orange)),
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

  static const double _gridPadding = 16;
  static const double _gridSpacing = 14;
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
    final preOrder = SaleStatusResolver.of(crop) == SaleStatus.preOrder;
    // The harvest date, else the farmer's latest growth stage; never a guess.
    final stage = CropStatusResolver.readableStage(crop.growthStage);
    final harvestText = crop.hasHarvestDate
        ? 'Harvest ${BuyerFormat.date(crop.harvestDate)}'
        : (stage.isNotEmpty ? 'Stage: $stage' : 'Harvest date not set');
    final unavailable = CartProvider.unavailableLabel(crop);
    final inCartKg = Provider.of<CartProvider>(context).quantityFor(crop.listingId);
    final stockText = !crop.hasAvailableKg
        ? 'Stock not set'
        : (crop.availableKg <= 0 ? 'Sold out' : BuyerFormat.stock(crop.availableKg, preorder: crop.isPreorder));

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => CropDetailsScreen(crop: crop)),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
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
                    Positioned(top: 8, left: 8, right: 44, child: _PhotoBadge(SaleStatusBadge(crop: crop))),
                    // Save this crop (Profile → Saved crops).
                    Positioned(
                      top: 4,
                      right: 4,
                      child: SaveListingButton(listingId: crop.listingId, title: crop.buyerDisplayName, onPhoto: true),
                    ),
                    // Stock problems already replace the top badge (Out of Stock).
                    if (unavailable != null && !SaleStatusBadge.hidesSaleStatus(crop))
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
                  TrText(
                    crop.buyerTitle,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (crop.buyerDescription != null)
                    TrText(
                      crop.buyerDescription!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12),
                    ),
                  const SizedBox(height: 4),
                  _InfoLine(
                    icon: crop.farmerVerified ? Icons.verified_outlined : Icons.person_outline,
                    // The same name as on the crop page and in Compare prices.
                    text: crop.buyerSellerName,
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
                  _InfoLine(
                    icon: Icons.event_outlined,
                    text: harvestText,
                    color: preOrder ? SaleStatusBadge.preOrderText : null,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        // Shrinks to fit at large text instead of cutting
                        // the price off.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: TrText(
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
            child: TrText(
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


/// The buyer's "Needs attention" above Browse: what to do next, one tap
/// away. Hidden when there is nothing to do.
class _BuyerNeedsAttention extends StatelessWidget {
  const _BuyerNeedsAttention();

  @override
  Widget build(BuildContext context) {
    final orders = Provider.of<OrderProvider>(context).orders;
    return ListenableBuilder(
      listenable: BuyerMessagesController.instance,
      builder: (context, _) {
        final items = <AttentionItem>[];
        final toPay = orders.where(orderAwaitsPayment).toList();
        if (toPay.isNotEmpty) {
          items.add(AttentionItem(
            key: 'pay',
            icon: Icons.account_balance_wallet_outlined,
            color: BuyerColors.orange,
            title: toPay.length == 1 ? 'Order #{id} arrived: please pay' : '{n} orders arrived: please pay',
            values: {'id': toPay.first.id ?? '', 'n': toPay.length},
            subtitle: 'Pay with GCash within 24 hours of arrival to avoid a Strike.',
            actionLabel: 'Pay',
            onAction: () async => BuyerSession.showDashboardTab(context, BuyerSession.ordersTab),
          ));
        }
        final unchosen = orders.where((o) => o.isV3 && o.status == 'accepted' && o.unchosenChoiceOpen).toList();
        if (unchosen.isNotEmpty) {
          items.add(AttentionItem(
            key: 'unchosen',
            icon: Icons.local_shipping_outlined,
            color: const Color(0xFF0277BD),
            title: unchosen.length == 1
                ? 'No delivery company chose Order #{id}'
                : 'No delivery company chose {n} orders',
            values: {'id': unchosen.first.id ?? '', 'n': unchosen.length},
            subtitle: 'Keep waiting, or cancel for free.',
            actionLabel: 'View',
            onAction: () async => BuyerSession.showDashboardTab(context, BuyerSession.ordersTab),
          ));
        }
        final unread = BuyerMessagesController.instance.unreadTotal;
        if (unread > 0) {
          items.add(AttentionItem(
            key: 'unread',
            icon: Icons.chat_bubble_outline,
            color: const Color(0xFF2E7D32),
            title: unread == 1 ? '1 unread message' : '{n} unread messages',
            values: {'n': unread},
            subtitle: 'Farmers and delivery companies are waiting for your reply.',
            actionLabel: 'Read',
            onAction: () async => BuyerSession.showDashboardTab(context, BuyerSession.messagesTab),
          ));
        }
        if (items.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: NeedsAttentionSection(items: items, collapsedCount: 2, accent: BuyerColors.orange),
        );
      },
    );
  }
}
