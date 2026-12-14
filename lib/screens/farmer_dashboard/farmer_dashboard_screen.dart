import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/farmer_listing_model.dart';
import '../../models/farmer_order_model.dart';
import '../../models/notification_model.dart';
import '../../providers/crop_opex_controller.dart';
import '../../providers/farmer_registration_provider.dart';
import '../../services/auth_service.dart';
import '../../services/crop_service.dart';
import '../../services/farm_service.dart';
import '../../services/farmer_service.dart';
import '../../services/listing_management_service.dart';
import '../../services/notification_service.dart';
import '../../services/opex_service.dart';
import '../../utils/number_input.dart';
import '../../widgets/icon_label_tile.dart';
import '../../widgets/notification_bell_button.dart';
import '../language_selection_screen.dart';
import 'crop_opex_sheets.dart';
import 'crops_tab.dart';
import 'farm_form_sheet.dart';
import 'farmer_crop_detail_sheet.dart';
import 'farmer_home_sections.dart';
import 'farmer_messages_screen.dart';
import 'farmer_orders_tab.dart';
import 'farmer_profile_tab.dart';
import 'opex_screen.dart';

const Color _primaryGreen = Color(0xFF4CAF50);
const Color _darkGreen = Color(0xFF2E7D32);
const Color _lightGreenBg = Color(0xFFE8F5E9);

final NumberFormat _peso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 0);
final NumberFormat _pesoCents = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);
final NumberFormat _kg = NumberFormat.decimalPattern('en_PH');

class FarmerDashboardScreen extends StatefulWidget {
  const FarmerDashboardScreen({super.key});

  @override
  State<FarmerDashboardScreen> createState() => _FarmerDashboardScreenState();
}

class _FarmerDashboardScreenState extends State<FarmerDashboardScreen> with WidgetsBindingObserver {
  static const int _pageSize = 20;

  /// Most crop calendars fetched at once for Upcoming harvests / alerts.
  static const int _calendarCap = 20;
  static const Duration _autoRefreshEvery = Duration(seconds: 60);

  /// Calendars change rarely; the 60 s refresh only refetches them this often.
  static const Duration _calendarMaxAge = Duration(minutes: 10);

  // Bottom bar tabs: HOME, CROPS, [+], ORDERS, PROFILE.
  static const int _tabHome = 0;
  static const int _tabCrops = 1;
  static const int _tabOrders = 2;
  static const int _tabProfile = 3;

  int _currentIndex = _tabHome;

  /// Crops tab: each crop's own OPEX list and total (shares OpexService's
  /// cache with the Expenses screen).
  final CropOpexController _cropOpex = CropOpexController();

  bool _isLoadingListings = false;
  bool _isLoadingMore = false;
  bool _listingsLoadedOnce = false;
  String? _listingsError;
  bool _hasMoreListings = false;
  List<FarmerListingModel> _farmerListings = [];
  Map<String, dynamic>? _userMap;

  /// Shared with the Orders tab and the sales summary.
  final FarmerOrdersController _orders = FarmerOrdersController();
  List<FarmerOrderModel>? _lastAlertedOrdersList;

  /// Crop calendars by listing id (only successfully loaded ones).
  final Map<String, ListingCalendar> _calendars = {};
  final Set<String> _calendarsInFlight = {};
  DateTime? _calendarsFetchedAt;

  Timer? _autoRefreshTimer;
  Future<void>? _refreshInFlight;
  bool _isLoggingOut = false;

  /// Pull-to-refresh on the notifications screen runs the full cycle.
  Future<void> _notificationRefresh() => _refreshAll(full: true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FarmService.instance.addListener(_onFarmServiceChanged);
    _orders.addListener(_onOrdersChanged);
    NotificationService.instance.refreshHandler = _notificationRefresh;
    _bootstrap();
    _startAutoRefresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FarmService.instance.removeListener(_onFarmServiceChanged);
    _orders.removeListener(_onOrdersChanged);
    _orders.dispose();
    _cropOpex.dispose();
    _autoRefreshTimer?.cancel();
    // Method tear-offs of the same object compare equal.
    if (NotificationService.instance.refreshHandler == _notificationRefresh) {
      NotificationService.instance.refreshHandler = null;
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isLoggingOut) return;
    if (state == AppLifecycleState.resumed) {
      _refreshAll(full: true);
      _startAutoRefresh();
    } else if (state == AppLifecycleState.paused) {
      // Don't poll the server while the app is in the background.
      _autoRefreshTimer?.cancel();
      _autoRefreshTimer = null;
    }
  }

  /// Reloads listings and orders every 60 seconds while in the foreground.
  void _startAutoRefresh() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = Timer.periodic(_autoRefreshEvery, (_) => _refreshAll());
  }

  String? get _currentUserId {
    final data = AuthService.currentUserData ?? _userMap;
    final id = data?['user_id'] ?? data?['id'];
    final text = id?.toString().trim();
    return (text == null || text.isEmpty) ? null : text;
  }

  Future<void> _attachUser() => Future.wait([
        NotificationService.instance.attachUser(_currentUserId),
        _orders.attachUser(_currentUserId),
      ]);

  Future<void> _bootstrap() async {
    // Stored read/seen state first, so the badge never flashes old alerts.
    await _attachUser();
    if (!mounted) return;
    await _refreshAll(full: true);
  }

  /// The refresh cycle: listings + orders (+ profile and farms when [full]),
  /// then alerts are recomputed and crop calendars refreshed in the
  /// background. Calls made while one is running share it.
  Future<void> _refreshAll({bool full = false}) {
    if (_isLoggingOut) return Future.value();
    return _refreshInFlight ??= _doRefresh(full).whenComplete(() => _refreshInFlight = null);
  }

  Future<void> _doRefresh(bool full) async {
    // Keeps the unread badge on the Messages icon current; never throws. Not
    // awaited, so a slow chat server can't hold up the refresh spinner.
    unawaited(FarmerMessagesController.instance.refresh());
    await Future.wait<void>([
      if (full) _loadProfile(),
      if (full) FarmService.instance.fetchFarms(),
      _loadListings(),
      _orders.reload(),
    ]);
    if (!mounted || _isLoggingOut) return;
    final fetchedAt = _calendarsFetchedAt;
    final stale = fetchedAt == null || DateTime.now().difference(fetchedAt) > _calendarMaxAge;
    // Not awaited: Home never waits for calendars.
    _loadCalendars(force: full || stale);
  }

  Future<void> _loadProfile() async {
    final userMap = await AuthService().fetchFarmerProfileAndFarm();
    if (userMap != null && mounted) {
      setState(() => _userMap = userMap);
      await _attachUser();
    }
  }

  Future<void> _loadListings() async {
    if (mounted) {
      setState(() {
        _isLoadingListings = true;
        _listingsError = null;
      });
    }

    // Keep as many listings as are already shown when refreshing.
    final result = await FarmerService().fetchFarmerListingsResult(limit: max(_pageSize, _farmerListings.length));
    if (!mounted || _isLoggingOut) return;

    setState(() {
      _isLoadingListings = false;
      _listingsError = result.error;
      // On failure keep what was already on screen rather than blanking it.
      if (result.error == null) {
        _farmerListings = result.page.results;
        _hasMoreListings = result.page.next != null;
        _listingsLoadedOnce = true;
        final ids = _farmerListings.map((l) => l.listingId).toSet();
        _calendars.removeWhere((id, _) => !ids.contains(id));
      }
    });
    _pushListingAlerts();
  }

  /// Retry buttons: listings, then the calendars of any newly shown listings
  /// (otherwise Upcoming harvests stays empty until the next timer tick).
  Future<void> _retryListings() async {
    await _loadListings();
    if (mounted && _listingsError == null) _loadCalendars();
  }

  Future<void> _loadMoreListings() async {
    if (_isLoadingMore || !_hasMoreListings) return;
    setState(() => _isLoadingMore = true);

    final result = await FarmerService().fetchFarmerListingsResult(limit: _pageSize, offset: _farmerListings.length);
    if (!mounted) return;

    setState(() {
      _isLoadingMore = false;
      if (result.error == null) {
        final known = _farmerListings.map((l) => l.listingId).toSet();
        _farmerListings = [
          ..._farmerListings,
          ...result.page.results.where((l) => !known.contains(l.listingId)),
        ];
        _hasMoreListings = result.page.next != null;
      }
    });

    if (result.error != null) {
      _showSnack(result.error!, error: true);
    } else {
      _pushListingAlerts();
      _loadCalendars();
    }
  }

  // --- Crop calendars (Upcoming harvests, harvest alerts, missing dates) ---

  /// Fetches calendars for up to [_calendarCap] listings shown on Home, in
  /// parallel. Without [force] only listings with no calendar yet are
  /// fetched. Failures are ignored: those listings just have no dates shown.
  Future<void> _loadCalendars({bool force = false}) async {
    if (!mounted || !_listingsLoadedOnce || _isLoggingOut) return;
    final targets = _homeListings
        .where((l) => l.listingId.isNotEmpty && !_calendarsInFlight.contains(l.listingId))
        .where((l) => force || !_calendars.containsKey(l.listingId))
        .take(_calendarCap)
        .map((l) => l.listingId)
        .toList();
    if (targets.isEmpty) {
      _pushHarvestAlerts();
      return;
    }

    setState(() => _calendarsInFlight.addAll(targets));
    final results = await Future.wait(targets.map(ListingManagementService.instance.fetchCalendar));
    if (!mounted || _isLoggingOut) return;

    setState(() {
      for (var i = 0; i < targets.length; i++) {
        final r = results[i];
        if (r.success && r.data != null) _calendars[targets[i]] = r.data!;
        _calendarsInFlight.remove(targets[i]);
      }
      if (results.any((r) => r.success)) _calendarsFetchedAt = DateTime.now();
    });
    _pushHarvestAlerts();
  }

  Future<void> _refreshCalendar(String listingId) async {
    if (listingId.isEmpty || _calendarsInFlight.contains(listingId)) return;
    _calendarsInFlight.add(listingId);
    final r = await ListingManagementService.instance.fetchCalendar(listingId);
    if (!mounted || _isLoggingOut) return;
    setState(() {
      _calendarsInFlight.remove(listingId);
      if (r.success && r.data != null) _calendars[listingId] = r.data!;
    });
    _pushHarvestAlerts();
  }

  // --- Alerts -----------------------------------------------------------

  void _pushListingAlerts() {
    final service = NotificationService.instance;
    if (_listingsError != null) {
      service.setSourceError(NotificationService.sourceListings, 'Couldn\'t load your listings.');
      return;
    }
    if (!_listingsLoadedOnce) return;
    service.replaceAlerts(
      NotificationService.sourceListings,
      NotificationService.alertsFromListings(_farmerListings),
      forgetResolved: true,
    );
  }

  void _pushHarvestAlerts() {
    if (!_listingsLoadedOnce) return;
    NotificationService.instance.replaceAlerts(
      NotificationService.sourceHarvests,
      NotificationService.alertsFromCalendars(_farmerListings, _calendars),
    );
  }

  void _onOrdersChanged() {
    if (!mounted || _isLoggingOut) return;
    setState(() {});
    if (_orders.isLoading) return;
    final service = NotificationService.instance;
    if (_orders.error != null) {
      service.setSourceError(NotificationService.sourceOrders, 'Couldn\'t load your orders.');
      return;
    }
    if (!_orders.loadedOnce) return;
    // Only compare orders when a new list arrived.
    final snapshot = _orders.orders;
    if (identical(_lastAlertedOrdersList, snapshot)) return;
    _lastAlertedOrdersList = snapshot;
    _trackOrderUpdates(snapshot);
  }

  /// Turns new orders, cancellations and deliveries since the last check
  /// into notifications, and shows a SnackBar for the ones that just came.
  Future<void> _trackOrderUpdates(List<FarmerOrderModel> orders) async {
    final service = NotificationService.instance;
    final fresh = await service.trackFarmerOrders(_currentUserId, orders);
    if (!mounted || _isLoggingOut) return;
    // Orders that arrive while the farmer is looking at the Orders tab are seen.
    if (_currentIndex == _tabOrders) {
      _orders.markAllSeen();
      service.markReadWhere((n) => n.type == AlertType.order);
    }
    showNewAlertsSnackBar(
      context,
      fresh,
      service: service,
      palette: NotificationPalette.farmer,
      onOpen: _handleAlertSelected,
    );
  }

  void _onFarmServiceChanged() {
    if (!mounted || _isLoggingOut) return;
    setState(() {});
    // A different farm filter may show listings whose calendar isn't loaded.
    _loadCalendars();
  }

  /// Opens the order (on the Orders tab) or the listing an alert is about.
  void _handleAlertSelected(NotificationModel alert) {
    if (!mounted) return;
    if (alert.opensOrders) {
      _selectTab(_tabOrders);
      final order = _orders.orders.where((o) => o.orderId == alert.orderId).firstOrNull;
      if (order != null) {
        showFarmerOrderDetailSheet(context, order);
      } else if (alert.orderId != null) {
        _showSnack('That order isn\'t in your loaded orders. Pull down on Orders to refresh.');
      }
      return;
    }
    final id = alert.listingId;
    final listing = _farmerListings.where((l) => l.listingId == id).firstOrNull;
    if (listing == null) {
      _showSnack('That listing is no longer in your list. Pull down on Home to refresh.');
      return;
    }
    if (_currentIndex != _tabHome) setState(() => _currentIndex = _tabHome);
    _openListingSheet(listing);
  }

  // --- Navigation & actions --------------------------------------------------

  void _selectTab(int index) {
    if (_isLoggingOut) return;
    setState(() => _currentIndex = index);
    if (index == _tabOrders) _onOrdersTabShown();
    if (index == _tabCrops) _cropOpex.ensureLoaded();
  }

  /// The centre `+` button: add a new crop or log an OPEX expense.
  Future<void> _showQuickActions() async {
    final action = await showCropsQuickActionsSheet(context);
    if (!mounted || action == null) return;
    switch (action) {
      case CropsQuickAction.addCrop:
        await _showPublishCropModal();
      case CropsQuickAction.logExpense:
        final saved = await showAddExpenseSheet(context, _cropOpex);
        if (saved && mounted) _showSnack('Expense added.');
    }
  }

  /// Reloads orders whenever the Orders tab is shown and marks them seen.
  Future<void> _onOrdersTabShown() async {
    await _orders.reload();
    if (!mounted || _currentIndex != _tabOrders || _orders.error != null) return;
    await _orders.markAllSeen();
    await NotificationService.instance.markReadWhere((n) => n.type == AlertType.order);
  }

  void _showSnack(String message, {bool error = false, SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red.shade700 : _darkGreen,
        behavior: SnackBarBehavior.floating,
        action: action,
      ));
  }

  Future<void> _openListingSheet(FarmerListingModel item) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => FarmerCropDetailSheet(
        listing: item,
        onRefreshNeeded: _loadListings,
      ),
    );
    if (!mounted) return;
    // Harvest dates may have been set in the sheet.
    _refreshCalendar(item.listingId);
  }

  Future<void> _restock(FarmerListingModel listing) async {
    final saved = await showRestockDialog(context, listing);
    if (!saved || !mounted) return;
    _showSnack('Stock updated for ${listing.title}.');
    await _loadListings();
  }

  Future<void> _showToBuyers(FarmerListingModel listing) async {
    final result = await FarmerService().updateListingWithMessage(listing.listingId, isActive: true);
    if (!mounted) return;
    if (result.success) {
      _showSnack('${listing.title} is now visible to buyers.');
      await _loadListings();
    } else {
      _showSnack(
        result.message,
        error: true,
        action: SnackBarAction(label: 'Retry', textColor: Colors.white, onPressed: () => _showToBuyers(listing)),
      );
    }
  }

  Future<void> _showPublishCropModal() async {
    final published = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => const _PublishListingSheet(),
    );

    if (published == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Crop listing published to the buyer marketplace!'),
          backgroundColor: _primaryGreen,
          behavior: SnackBarBehavior.floating,
        ),
      );
      await _loadListings();
      _loadCalendars();
      // The new crop belongs in the Crops tab too.
      if (_cropOpex.hasLoaded) unawaited(_cropOpex.refresh());
    }
  }

  Future<void> _addFarm() async {
    // Adding a farm selects it in FarmService; keep the farmer's own Home filter.
    final previous = FarmService.instance.selectedFarm;
    final added = await showFarmFormSheet(context: context);
    if (!mounted || !added) return;
    FarmService.instance.selectFarm(previous);
    _refreshAll(full: true);
  }

  Future<void> _logout() async {
    if (_isLoggingOut) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You\'ll need to sign in again to manage your listings and orders.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log out', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isLoggingOut = true);
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(child: CircularProgressIndicator(color: Colors.white)),
      ),
    );

    await AuthService().logout();
    // Nothing of this account may leak into the next login. Each reset is
    // guarded so one failing can't stop the others or the navigation.
    for (final reset in <void Function()>[
      FarmService.instance.resetSession,
      CropService.savedCrops.clear,
      NotificationService.instance.reset,
      OpexService.instance.resetSession,
      _orders.reset,
      // Chats of this account (list, unread count, photo links).
      FarmerMessagesController.instance.reset,
    ]) {
      try {
        reset();
      } catch (e) {
        debugPrint('Session reset step failed: $e');
      }
    }

    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const LanguageSelectionScreen()),
      (route) => false,
    );
  }

  // --- Derived Home data -------------------------------------------------------

  /// Listings shown on Home: all, or only the farm chosen in Profile.
  List<FarmerListingModel> get _homeListings {
    final farmId = FarmService.instance.selectedFarmId;
    if (farmId == null) return _farmerListings;
    return _farmerListings.where((l) => l.farmId == farmId).toList();
  }

  List<AttentionItem> _attentionItems(List<FarmerListingModel> listings) {
    final items = <AttentionItem>[];

    final newOrders = _orders.newOrders;
    if (newOrders.isNotEmpty) {
      final first = newOrders.first;
      final buyer = first.buyerDisplayName;
      items.add(AttentionItem(
        key: 'new_orders',
        icon: Icons.shopping_bag_rounded,
        color: Colors.orange.shade800,
        title: newOrders.length == 1 ? '1 new order' : '${newOrders.length} new orders',
        subtitle: newOrders.length == 1
            ? [
                first.cropName,
                if (first.quantityKg != null) '${_kg.format(first.quantityKg)} kg',
                if (buyer != null) 'from $buyer',
              ].join(' • ')
            : 'Buyers reserved your produce since you last checked.',
        actionLabel: 'View',
        onAction: () async => _selectTab(_tabOrders),
      ));
    }

    for (final l in listings.where((l) => l.isSoldOut)) {
      items.add(AttentionItem(
        key: 'restock_${l.listingId}',
        icon: Icons.remove_shopping_cart_outlined,
        color: Colors.red.shade600,
        title: 'Sold out: ${l.title}',
        subtitle: 'Buyers can\'t order it until you add stock.',
        actionLabel: 'Restock',
        onAction: () => _restock(l),
      ));
    }

    for (final l in listings.where(
      (l) => l.isActive && !l.isSoldOut && l.availableStockKg < NotificationService.lowStockThresholdKg,
    )) {
      items.add(AttentionItem(
        key: 'low_${l.listingId}',
        icon: Icons.inventory_2_outlined,
        color: Colors.amber.shade800,
        title: 'Low stock: ${l.title}',
        subtitle: 'Only ${_kg.format(l.availableStockKg)} kg left for buyers.',
        actionLabel: 'Update stock',
        onAction: () => _restock(l),
      ));
    }

    for (final l in listings.where((l) => !l.isActive && !l.isSoldOut)) {
      items.add(AttentionItem(
        key: 'hidden_${l.listingId}',
        icon: Icons.visibility_off_outlined,
        color: Colors.blueGrey.shade600,
        title: 'Hidden: ${l.title}',
        subtitle: '${_kg.format(l.availableStockKg)} kg in stock, but buyers can\'t see it.',
        actionLabel: 'Show to buyers',
        onAction: () => _showToBuyers(l),
      ));
    }

    for (final l in listings.where((l) => l.isActive)) {
      final calendar = _calendars[l.listingId];
      // Only when the calendar actually loaded and has no harvest dates.
      if (calendar == null || calendar.harvestingStart != null || calendar.harvestingEnd != null) continue;
      items.add(AttentionItem(
        key: 'dates_${l.listingId}',
        icon: Icons.event_outlined,
        color: _darkGreen,
        title: 'No harvest dates: ${l.title}',
        subtitle: 'Set them so buyers see whether it\'s Ready or still Growing.',
        actionLabel: 'Set dates',
        onAction: () => _openListingSheet(l),
      ));
    }

    return items;
  }

  List<UpcomingHarvest> _upcomingHarvests(List<FarmerListingModel> listings) {
    final out = <UpcomingHarvest>[];
    for (final l in listings) {
      final calendar = _calendars[l.listingId];
      if (calendar == null) continue;
      final timing = harvestTimingOf(calendar);
      if (timing != null) out.add(UpcomingHarvest(l, timing));
    }
    out.sort((a, b) => a.timing.sortKey.compareTo(b.timing.sortKey));
    return out;
  }

  // --- Build -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final farmerProvider = Provider.of<FarmerRegistrationProvider>(context);
    final userData = AuthService.currentUserData ?? _userMap ?? {};

    final first = (userData['first_name'] ?? userData['firstname'] ?? '').toString().trim();
    final last = (userData['last_name'] ?? userData['lastname'] ?? '').toString().trim();
    String farmerName = '$first $last'.trim();
    if (farmerName.isEmpty) {
      farmerName = (userData['full_name'] ?? userData['name'] ?? userData['username'] ?? farmerProvider.model.fullName)
          .toString()
          .trim();
    }
    if (farmerName.isEmpty) farmerName = 'Farmer';

    return Scaffold(
      backgroundColor: const Color(0xFFF9FBF9),
      body: SafeArea(
        child: IndexedStack(
          index: _currentIndex,
          children: [
            _buildHomeTab(farmerName),
            CropsTab(controller: _cropOpex, onAddCrop: _showPublishCropModal),
            FarmerOrdersTab(controller: _orders),
            FarmerProfileTab(
              initialUser: userData.isNotEmpty ? userData : null,
              listings: _listingsLoadedOnce ? _farmerListings : null,
              onFarmsChanged: () => _refreshAll(full: true),
              onLogout: _logout,
              onAlertSelected: _handleAlertSelected,
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showQuickActions,
        tooltip: 'Add a crop or log an expense',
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
          // Two equal-width items on each side of the docked `+` button.
          child: Row(
            children: [
              Expanded(child: _buildNavItem(_tabHome, Icons.home_rounded, 'HOME')),
              Expanded(child: _buildNavItem(_tabCrops, Icons.eco_rounded, 'CROPS')),
              const SizedBox(width: 72), // Room for the centre FAB and its notch
              Expanded(
                child: _buildNavItem(_tabOrders, Icons.shopping_bag_rounded, 'ORDERS', showDot: _orders.newOrders.isNotEmpty),
              ),
              Expanded(child: _buildNavItem(_tabProfile, Icons.person_rounded, 'PROFILE')),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label, {bool showDot = false}) {
    final bool isSelected = _currentIndex == index;
    return InkWell(
      onTap: () => _selectTab(index),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 4.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(icon, color: isSelected ? _primaryGreen : Colors.grey.shade400, size: 24),
                if (showDot)
                  Positioned(
                    top: -1,
                    right: -3,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: Colors.redAccent,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            // Shrinks the label to fit the bar when the Font Size is large.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    color: isSelected ? _primaryGreen : Colors.grey.shade400,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- TAB 1: HOME DASHBOARD ---
  Widget _buildHomeTab(String farmerName) {
    final selectedFarm = FarmService.instance.selectedFarm;
    final listings = _homeListings;
    final attention = _listingsLoadedOnce ? _attentionItems(listings) : const <AttentionItem>[];
    final harvests = _upcomingHarvests(listings);

    return RefreshIndicator(
      color: _primaryGreen,
      onRefresh: () => _refreshAll(full: true),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(farmerName),
            if (selectedFarm != null) ...[
              const SizedBox(height: 12),
              FarmFilterChip(
                farmName: selectedFarm.name.isNotEmpty ? selectedFarm.name : 'Farm #${selectedFarm.id}',
                onClear: () => FarmService.instance.selectFarm(null),
              ),
            ],
            const SizedBox(height: 20),
            _buildMetrics(listings),
            const SizedBox(height: 14),
            SalesSummaryCard(
              controller: _orders,
              onOpenOrders: () => _selectTab(_tabOrders),
              showsAllFarms: selectedFarm != null,
            ),
            const SizedBox(height: 20),
            _buildShortcuts(),
            if (attention.isNotEmpty) ...[
              const SizedBox(height: 24),
              NeedsAttentionSection(items: attention),
            ],
            if (harvests.isNotEmpty) ...[
              const SizedBox(height: 24),
              UpcomingHarvestsStrip(harvests: harvests, onOpen: _openListingSheet),
            ],
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Expanded: the title wraps instead of pushing PUBLISH off screen.
                const Expanded(
                  child: Text('My Crops & Listings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black87)),
                ),
                TextButton.icon(
                  onPressed: _showPublishCropModal,
                  icon: const Icon(Icons.add_circle, color: _primaryGreen, size: 18),
                  label: const Text('PUBLISH', style: TextStyle(color: _primaryGreen, fontWeight: FontWeight.bold, fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildListingsSection(listings, selectedFarm),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(String farmerName) {
    return Row(
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: _primaryGreen.withValues(alpha: 0.15),
            shape: BoxShape.circle,
            border: Border.all(color: _primaryGreen, width: 2),
          ),
          child: Center(
            child: Text(
              farmerName.characters.first.toUpperCase(),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: _darkGreen),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$_greeting, $farmerName!',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black87),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                DateFormat('EEEE, MMMM d').format(DateTime.now()),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ],
          ),
        ),
        const FarmerMessagesButton(),
        NotificationBellButton(onAlertSelected: _handleAlertSelected),
      ],
    );
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  Widget _buildMetrics(List<FarmerListingModel> listings) {
    // Until listings have loaded successfully the totals would be wrong.
    final bool ready = _listingsLoadedOnce;

    final stockValue = listings
        .where((l) => l.isActive)
        .fold(0.0, (sum, l) => sum + l.availableStockKg * l.pricePerKg);
    final visible = listings.where((l) => l.isActive).length;
    final soldOut = listings.where((l) => l.isSoldOut).length;

    return Row(
      children: [
        Expanded(
          child: _buildMetricCard(
            title: 'STOCK VALUE',
            value: ready ? _peso.format(stockValue) : '—',
            badgeText: 'Visible stock × your price',
            badgeColor: _darkGreen,
            badgeBg: _lightGreenBg,
            valueColor: _primaryGreen,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _buildMetricCard(
            title: 'LISTINGS',
            value: ready ? '${listings.length}${_hasMoreListings ? '+' : ''}' : '—',
            badgeText: soldOut > 0 ? '$visible visible • $soldOut sold out' : '$visible visible to buyers',
            badgeColor: Colors.orange.shade800,
            badgeBg: Colors.orange.shade50,
            valueColor: Colors.deepOrange,
          ),
        ),
      ],
    );
  }

  Widget _buildShortcuts() {
    final newOrders = _orders.newOrders.length;
    final shortcuts = <(String, IconData, VoidCallback, String?)>[
      ('Add Crop', Icons.add_circle_outline, _showPublishCropModal, null),
      ('Add Farm', Icons.landscape_outlined, _addFarm, null),
      (
        'Expenses',
        Icons.receipt_long_outlined,
        () => Navigator.push(context, MaterialPageRoute(builder: (context) => const OpexScreen())),
        null,
      ),
      ('Orders', Icons.shopping_bag_outlined, () => _selectTab(_tabOrders), newOrders > 0 ? '$newOrders' : null),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('QUICK SHORTCUTS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 0.8)),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final (label, icon, onTap, badge) in shortcuts) ...[
              Expanded(child: IconLabelTile(label: label, icon: icon, onTap: onTap, badgeText: badge)),
              if (label != shortcuts.last.$1) const SizedBox(width: 10),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildListingsSection(List<FarmerListingModel> listings, FarmModel? selectedFarm) {
    if (_isLoadingListings && _farmerListings.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator(color: _primaryGreen)),
      );
    }

    if (_listingsError != null && _farmerListings.isEmpty) {
      return _buildErrorState(_listingsError!);
    }

    if (_farmerListings.isEmpty) {
      return _buildEmptyCropsState();
    }

    if (listings.isEmpty && selectedFarm != null) {
      return _buildEmptyFarmState(selectedFarm);
    }

    return Column(
      children: [
        if (_listingsError != null) _buildStaleBanner(_listingsError!),
        ...listings.map(_buildCropListingCard),
        if (_hasMoreListings)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: _isLoadingMore
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(color: _primaryGreen, strokeWidth: 2),
                  )
                : OutlinedButton(
                    onPressed: _loadMoreListings,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _darkGreen,
                      side: const BorderSide(color: _primaryGreen),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Load more listings', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
          ),
      ],
    );
  }

  Widget _buildErrorState(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.red.shade100),
      ),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 40, color: Colors.red.shade400),
          const SizedBox(height: 12),
          const Text('Couldn\'t load your listings', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87)),
          const SizedBox(height: 6),
          Text(message, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _isLoadingListings ? null : _retryListings,
            icon: const Icon(Icons.refresh, size: 18, color: Colors.white),
            label: const Text('Try again', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: _primaryGreen,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  /// Shown above listings that are still on screen after a refresh failed.
  Widget _buildStaleBanner(String message) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: Colors.amber.shade50, borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 16, color: Colors.amber.shade900),
          const SizedBox(width: 8),
          Expanded(
            child: Text('$message Showing your last loaded listings.', style: TextStyle(fontSize: 11, color: Colors.amber.shade900)),
          ),
          TextButton(onPressed: _isLoadingListings ? null : _retryListings, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _buildEmptyFarmState(FarmModel farm) {
    final name = farm.name.isNotEmpty ? farm.name : 'Farm #${farm.id}';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        children: [
          const Icon(Icons.landscape_outlined, size: 36, color: _primaryGreen),
          const SizedBox(height: 10),
          Text('No listings for $name', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.black87)),
          const SizedBox(height: 6),
          Text(
            'You have ${_farmerListings.length} listing(s) on your other farms.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => FarmService.instance.selectFarm(null),
            style: OutlinedButton.styleFrom(
              foregroundColor: _darkGreen,
              side: const BorderSide(color: _primaryGreen),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Show all farms', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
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
            decoration: const BoxDecoration(color: _lightGreenBg, shape: BoxShape.circle),
            child: const Icon(Icons.eco_rounded, size: 40, color: _primaryGreen),
          ),
          const SizedBox(height: 16),
          const Text('No crops listed yet', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87)),
          const SizedBox(height: 8),
          const Text(
            'Publish your harvest so commercial buyers can find and order it in the marketplace.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: _showPublishCropModal,
            icon: const Icon(Icons.add, size: 20, color: Colors.white),
            label: const Text('Publish your first crop', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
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
    final Color statusColor = item.isSoldOut ? Colors.red : (item.isActive ? _darkGreen : Colors.grey);
    final String statusText = item.isSoldOut ? 'Sold out' : (item.isActive ? 'Visible to buyers' : 'Hidden from buyers');
    final IconData statusIcon = item.isSoldOut
        ? Icons.remove_shopping_cart_outlined
        : (item.isActive ? Icons.visibility : Icons.visibility_off);
    final calendar = _calendars[item.listingId];
    final timing = calendar == null ? null : harvestTimingOf(calendar);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 8, offset: const Offset(0, 2)),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openListingSheet(item),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _buildListingThumbnail(item),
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
                            [
                              ?_farmLabel(item),
                              if (item.batchNumber != null && item.batchNumber!.isNotEmpty) item.batchNumber!,
                            ].join(' • '),
                            style: const TextStyle(fontSize: 12, color: Colors.grey),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_kg.format(item.availableStockKg)} kg available',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: item.isSoldOut ? Colors.red : Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _pesoCents.format(item.pricePerKg),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: _primaryGreen),
                        ),
                        const Text('/ kg', style: TextStyle(fontSize: 10, color: Colors.grey)),
                      ],
                    ),
                  ],
                ),
                const Divider(height: 20),
                Row(
                  children: [
                    Icon(statusIcon, size: 16, color: statusColor),
                    const SizedBox(width: 4),
                    Text(statusText, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: statusColor)),
                    if (timing != null) ...[
                      const SizedBox(width: 8),
                      Icon(Icons.agriculture_outlined, size: 14, color: Colors.orange.shade800),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          timing.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.orange.shade800),
                        ),
                      ),
                    ],
                    const Spacer(),
                    if (item.stagePhotos.isNotEmpty) ...[
                      Icon(Icons.photo_library_outlined, size: 14, color: Colors.grey.shade600),
                      const SizedBox(width: 3),
                      Text('${item.stagePhotos.length}', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                      const SizedBox(width: 10),
                    ],
                    const Text('Manage', style: TextStyle(fontSize: 11, color: _primaryGreen, fontWeight: FontWeight.bold)),
                    const Icon(Icons.chevron_right, size: 16, color: _primaryGreen),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The listing's real farm name (listings only carry farm_id), or null.
  String? _farmLabel(FarmerListingModel item) {
    final id = item.farmId;
    if (id != null) {
      final farm = FarmService.instance.farms.where((f) => f.id == id).firstOrNull;
      if (farm != null && farm.name.isNotEmpty) return farm.name;
      return 'Farm #$id';
    }
    // FarmerListingModel falls back to 'My Farm' when the server sent no name.
    return item.farmName == 'My Farm' ? null : item.farmName;
  }

  Widget _buildListingThumbnail(FarmerListingModel item) {
    final crop = item.cropIcon;
    final emoji = Center(child: Text(crop.emoji, style: const TextStyle(fontSize: 28)));
    return Container(
      width: 52,
      height: 52,
      // Same crop tint as on the buyer side, so a crop looks the same everywhere.
      decoration: BoxDecoration(color: crop.color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: (item.imageUrl != null && item.imageUrl!.startsWith('http'))
          ? Image.network(item.imageUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => emoji)
          : emoji,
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
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: valueColor)),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(8)),
            child: Text(
              badgeText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: badgeColor),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet for publishing a new listing. It loads the farmer's own farms
/// and the server's crop types, so the listing is never attached to a
/// guessed farm or crop. Pops `true` once the listing is published.
class _PublishListingSheet extends StatefulWidget {
  const _PublishListingSheet();

  @override
  State<_PublishListingSheet> createState() => _PublishListingSheetState();
}

class _PublishListingSheetState extends State<_PublishListingSheet> {
  final _titleCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _stockCtrl = TextEditingController();
  final _batchCtrl = TextEditingController();

  bool _isLoadingOptions = true;
  String? _optionsError;
  List<FarmModel> _farms = [];
  List<String> _cropTypes = [];

  FarmModel? _selectedFarm;
  String? _selectedCropType;
  bool _isActive = true;
  bool _isSubmitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    // fetchFarms notifies FarmService listeners (the dashboard, the profile
    // tab) synchronously; doing that while this sheet is being built makes
    // them call setState during build. Start after the first frame instead.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadOptions();
    });
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _priceCtrl.dispose();
    _stockCtrl.dispose();
    _batchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _isLoadingOptions = true;
      _optionsError = null;
    });

    final results = await Future.wait([
      FarmService.instance.fetchFarms(),
      CropService.fetchCropTypes(),
    ]);
    if (!mounted) return;

    final farms = results[0] as List<FarmModel>;
    // fetchCropTypes falls back to a built-in name list when the server is
    // unreachable; those names have no server id and can't be published.
    final types = (results[1] as List<String>).where((t) => CropService.getCropTypeId(t) != null).toList();

    setState(() {
      _isLoadingOptions = false;
      _farms = farms;
      _cropTypes = types;
      _selectedFarm = farms.length == 1 ? farms.first : FarmService.instance.selectedFarm;
      if (_selectedFarm != null && !farms.any((f) => f.id == _selectedFarm!.id)) _selectedFarm = null;
      if (types.isEmpty) {
        _optionsError = 'Couldn\'t load crop types from the server. Check your connection and try again.';
      }
    });
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim().isNotEmpty ? _titleCtrl.text.trim() : (_selectedCropType ?? '');
    final price = DecimalInput.parse(_priceCtrl.text);
    final stock = DecimalInput.parse(_stockCtrl.text);
    // Price must be more than 0, stock 0 or more (both in kg, 2 decimals).
    final priceError = DecimalInput.check(_priceCtrl.text, fieldName: 'Price per kg');
    final stockError = DecimalInput.check(_stockCtrl.text, fieldName: 'Available stock', allowZero: true);

    String? error;
    if (_selectedFarm == null) {
      error = 'Choose which farm this crop is from.';
    } else if (_selectedCropType == null) {
      error = 'Choose a crop type.';
    } else if (title.isEmpty) {
      error = 'Enter a listing title.';
    } else if (title.length > 255) {
      error = 'Keep the listing title under 255 characters.';
    } else if (priceError != null) {
      error = priceError;
    } else if (stockError != null) {
      error = stockError;
    }
    if (error != null) {
      setState(() => _errorText = error);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });

    final res = await FarmerService().publishListing(
      title: title,
      pricePerKg: price!,
      isActive: _isActive,
      batchNumber: _batchCtrl.text.trim(),
      availableStockKg: stock,
      farmId: _selectedFarm!.id,
      cropTypeId: CropService.getCropTypeId(_selectedCropType!),
    );
    if (!mounted) return;

    if (res.success) {
      Navigator.pop(context, true);
    } else {
      // Keep the sheet open so the farmer doesn't have to retype everything.
      setState(() {
        _isSubmitting = false;
        _errorText = res.message;
      });
    }
  }

  InputDecoration _decoration(String label, {String? hint, String? prefix, String? suffix}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixText: prefix,
      suffixText: suffix,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    );
  }

  @override
  Widget build(BuildContext context) {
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
            const Text('PUBLISH CROP TO BUYER MARKETPLACE', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: _darkGreen)),
            const SizedBox(height: 16),
            if (_isLoadingOptions)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: CircularProgressIndicator(color: _primaryGreen)),
              )
            else if (_farms.isEmpty)
              _buildNoFarmsMessage()
            else if (_optionsError != null)
              _buildOptionsError()
            else
              ..._buildForm(),
          ],
        ),
      ),
    );
  }

  Widget _buildNoFarmsMessage() {
    return Column(
      children: [
        const Icon(Icons.landscape_outlined, size: 40, color: _primaryGreen),
        const SizedBox(height: 10),
        const Text('Add a farm first', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text(
          'Every listing belongs to one of your farms. Add your farm, then publish your crop.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: _primaryGreen),
          onPressed: () async {
            final added = await showFarmFormSheet(context: context);
            if (added && mounted) _loadOptions();
          },
          icon: const Icon(Icons.add, color: Colors.white),
          label: const Text('Add Farm', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }

  Widget _buildOptionsError() {
    return Column(
      children: [
        Icon(Icons.cloud_off_rounded, size: 40, color: Colors.red.shade400),
        const SizedBox(height: 10),
        Text(_optionsError!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 12),
        TextButton.icon(onPressed: _loadOptions, icon: const Icon(Icons.refresh), label: const Text('Try again')),
      ],
    );
  }

  List<Widget> _buildForm() {
    return [
      DropdownButtonFormField<int>(
        initialValue: _selectedFarm?.id,
        decoration: _decoration('Farm'),
        isExpanded: true,
        items: [
          for (final farm in _farms) DropdownMenuItem(value: farm.id, child: Text(farm.name, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: _isSubmitting
            ? null
            : (id) => setState(() => _selectedFarm = _farms.firstWhere((f) => f.id == id)),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        initialValue: _selectedCropType,
        decoration: _decoration('Crop type'),
        isExpanded: true,
        items: [
          for (final type in _cropTypes) DropdownMenuItem(value: type, child: Text(type, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: _isSubmitting ? null : (type) => setState(() => _selectedCropType = type),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _titleCtrl,
        enabled: !_isSubmitting,
        textCapitalization: TextCapitalization.sentences,
        decoration: _decoration(
          'Listing title (optional)',
          hint: _selectedCropType != null ? 'Defaults to "$_selectedCropType"' : 'e.g. Fresh Yellow Corn (Mais)',
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _priceCtrl,
              enabled: !_isSubmitting,
              keyboardType: DecimalInput.keyboard,
              // Digits and one dot, at most 2 decimals (server: 12 digits, 2 decimals).
              inputFormatters: [DecimalInput.formatter(decimals: 2, maxIntegerDigits: 10)],
              decoration: _decoration('Price / kg', prefix: '₱ '),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _stockCtrl,
              enabled: !_isSubmitting,
              keyboardType: DecimalInput.keyboard,
              inputFormatters: [DecimalInput.formatter(decimals: 2, maxIntegerDigits: 10)],
              decoration: _decoration('Available stock', suffix: 'kg'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _batchCtrl,
        enabled: !_isSubmitting,
        decoration: _decoration('Batch number (optional)'),
      ),
      const SizedBox(height: 4),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        activeThumbColor: _primaryGreen,
        title: const Text('Visible to buyers immediately', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        value: _isActive,
        onChanged: _isSubmitting ? null : (val) => setState(() => _isActive = val),
      ),
      const SizedBox(height: 8),
      if (_errorText != null) ...[
        Text(_errorText!, style: const TextStyle(fontSize: 12, color: Colors.red, fontWeight: FontWeight.bold)),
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
          onPressed: _isSubmitting ? null : _submit,
          child: _isSubmitting
              ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
              : const Text('Publish Produce Listing', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
        ),
      ),
    ];
  }
}
