import 'dart:async';
import '../../widgets/map_pin_banner.dart';
import '../../services/ratings_service.dart';
import 'package:farmm/theme/app_theme.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import '../../widgets/first_time_guide.dart';
import '../../utils/stable_network_image.dart';
import 'package:flutter/services.dart';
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
import '../../widgets/icon_label_tile.dart';
import '../../widgets/notification_bell_button.dart';
import '../language_selection_screen.dart';
import 'crop_opex_sheets.dart';
import 'crops_calendar_screen.dart';
import 'crops_tab.dart';
import 'farm_form_sheet.dart';
import '../../widgets/drop_section.dart' show keepDropdownInView;
import '../../widgets/pull_down_to_close.dart';
import 'crop_info.dart';
import 'farmer_crop_detail_sheet.dart';
import 'farmer_home_sections.dart';
import 'farmer_messages_screen.dart';
import 'farmer_orders_tab.dart';
import 'farmer_profile_tab.dart';
import 'opex_screen.dart';
import 'publish_listing_sheet.dart';
import '../../localization/app_phrases.dart';
import '../../services/farmer_order_auto_reply.dart';
import '../../services/phone_alerts.dart';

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

  /// Back on Home twice within this time closes the app (same as the buyer side).
  static const Duration _exitWindow = Duration(seconds: 2);

  /// Runs for [_exitWindow] after the first Back on Home.
  Timer? _exitTimer;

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

  /// Crops opened on Home (each crop is a short row until tapped).
  /// Opening one closes the other.
  String? _openCropId;
  final Set<String> _calendarsInFlight = {};
  DateTime? _calendarsFetchedAt;

  /// The tabs as last built. A tab is built when first opened, and a hidden
  /// one isn't rebuilt on every refresh: it is brought up to date when shown.
  final Map<int, Widget> _tabs = {};

  /// Coming back to the app within this time reloads only listings and
  /// orders, not the profile, farms and payouts too.
  static const Duration _fullRefreshEvery = Duration(minutes: 5);
  DateTime? _lastFullRefresh;

  Timer? _autoRefreshTimer;
  Future<void>? _refreshInFlight;
  bool _isLoggingOut = false;

  /// Pull-to-refresh on the notifications screen runs the full cycle.
  Future<void> _notificationRefresh() => _refreshAll(full: true);

  @override
  void initState() {
    super.initState();
    // Ratings Due: rate or skip first (opens the rating screen when due).
    RatingsDue.check(force: true);
    // Order updates in the phone's notification bar (asks once).
    PhoneAlerts.instance.askPermission();
    // Accepting an order (or a buyer withdrawing one) changes the stock.
    _orders.onStockChanged = () {
      if (mounted) _loadListings();
    };
    WidgetsBinding.instance.addObserver(this);
    FarmService.instance.addListener(_onFarmServiceChanged);
    _orders.addListener(_onOrdersChanged);
    NotificationService.instance.refreshHandler = _notificationRefresh;
    _bootstrap();
    _startAutoRefresh();
    // The short guide, the first time this account opens Home here.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FirstTimeGuide.showIfNew(context, GuideRole.farmer);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FarmService.instance.removeListener(_onFarmServiceChanged);
    _orders.removeListener(_onOrdersChanged);
    _orders.dispose();
    _cropOpex.dispose();
    _autoRefreshTimer?.cancel();
    _exitTimer?.cancel();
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
      final last = _lastFullRefresh;
      _refreshAll(full: last == null || DateTime.now().difference(last) > _fullRefreshEvery);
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
        FarmerOrderAutoReply.instance.attach(_currentUserId),
      ]);

  Future<void> _bootstrap() async {
    // Stored read/seen state first, so the badge never flashes old alerts.
    await _attachUser();
    if (!mounted) return;
    await _refreshAll(full: true);
  }

  /// Bumped by a full refresh so the Payouts card loads again.
  int _payoutsRefresh = 0;

  /// The refresh cycle: listings + orders (+ profile and farms when [full]),
  /// then alerts are recomputed and crop calendars refreshed in the
  /// background. Calls made while one is running share it.
  Future<void> _refreshAll({bool full = false}) {
    if (_isLoggingOut) return Future.value();
    // No setState: the listings load that follows rebuilds Home.
    if (full) _payoutsRefresh++;
    return _refreshInFlight ??= _doRefresh(full).whenComplete(() => _refreshInFlight = null);
  }

  Future<void> _doRefresh(bool full) async {
    if (full) _lastFullRefresh = DateTime.now();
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
    _isLoadingListings = true;
    // A quiet refresh changes nothing on screen until its answer comes.
    if (mounted && (_farmerListings.isEmpty || _listingsError != null)) {
      setState(() => _listingsError = null);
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
        _useListCalendars(_farmerListings);
      }
    });
    if (result.error == null) {
      _shareListings();
      // The list carries the calendars, so harvest alerts are current too.
      _pushHarvestAlerts();
    } else {
      _pushListingAlerts();
    }
    // Orders that arrived before the listings are checked for alerts now,
    // with the farmer's crop names (nothing happens if they already were).
    _onOrdersChanged();
  }

  /// Hands freshly loaded listings to the other screens that show them, so
  /// an edit made anywhere shows up everywhere right away.
  void _shareListings() {
    // Crops tab, Expenses screen and sales report (names, price, visibility).
    OpexService.instance.syncListings(_farmerListings, complete: !_hasMoreListings);
    // Orders name a typed crop by its type ("Other"); use the farmer's name.
    _orders.useListingNames(_farmerListings);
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
        _useListCalendars(result.page.results);
      }
    });

    if (result.error != null) {
      _showSnack(result.error!, error: true);
    } else {
      _shareListings();
      _pushListingAlerts();
      _loadCalendars();
    }
  }

  // --- Crop calendars (Upcoming harvests, harvest alerts, missing dates) ---

  /// The listing list carries each crop's calendar: keep those, so only a
  /// listing without one is asked for on its own.
  void _useListCalendars(List<FarmerListingModel> listings) {
    for (final l in listings) {
      final calendar = l.calendar;
      if (calendar != null) _calendars[l.listingId] = calendar;
    }
  }

  /// Fetches calendars for up to [_calendarCap] listings shown on Home, in
  /// parallel. Without [force] only listings with no calendar yet are
  /// fetched. Failures are ignored: those listings just have no dates shown.
  Future<void> _loadCalendars({bool force = false}) async {
    if (!mounted || !_listingsLoadedOnce || _isLoggingOut) return;
    final targets = _homeListings
        .where((l) => l.calendar == null && l.listingId.isNotEmpty && !_calendarsInFlight.contains(l.listingId))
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
      NotificationService.alertsFromListings(
        _farmerListings,
        preorderListingIds: {
          for (final e in _calendars.entries)
            if (e.value.setsUpPreorders) e.key,
        },
      ),
      forgetResolved: true,
    );
  }

  void _pushHarvestAlerts() {
    if (!_listingsLoadedOnce) return;
    // Harvest dates also give open orders their estimated delivery.
    _orders.useCropCalendars(_farmerListings, _calendars);
    // ...and tell Preorder listings (no stock yet) from sold-out ones.
    _pushListingAlerts();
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
    // Wait for the first listings load: until then orders of a typed crop
    // still read "Other", and an alert keeps the name it was made with.
    // _loadListings calls this again when it ends.
    if (!_listingsLoadedOnce && _listingsError == null) return;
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
        showFarmerOrderDetailSheet(context, order, estimate: _orders.deliveryEstimateFor(order));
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

  /// The Orders tab, with the order itself open when there is only one.
  void _openOrders(List<FarmerOrderModel> orders) {
    final only = orders.length == 1 ? orders.first : null;
    _selectTab(_tabOrders);
    if (only != null) showFarmerOrderDetailSheet(context, only, estimate: _orders.deliveryEstimateFor(only));
  }

  /// A crop opened from the Crops tab or the calendar of all crops.
  Future<void> _openCropFromList(FarmerListingModel listing, CropSection section) async {
    await _openListingSheet(listing, section: section);
    // Its expenses or price may have changed in the sheet: reload that crop
    // only. New stock, price and dates come with the listings.
    if (mounted) unawaited(_cropOpex.retryCrop(listing.listingId));
  }

  void _openCalendar() {
    _cropOpex.ensureLoaded();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CropsCalendarScreen(controller: _cropOpex, onOpenListing: _openCropFromList),
      ),
    );
  }

  // --- Navigation & actions --------------------------------------------------

  void _selectTab(int index) {
    if (_isLoggingOut) return;
    setState(() => _currentIndex = index);
    if (index == _tabOrders) _onOrdersTabShown();
    if (index == _tabCrops) _cropOpex.ensureLoaded();
  }

  /// Android Back on the dashboard itself (sheets, dialogs and pushed screens
  /// close first on their own). Another tab goes back to Home; on Home a
  /// second Back within 2 seconds closes the app, so one stray press can't.
  void _onBackPressed(bool didPop, Object? result) {
    if (didPop || _isLoggingOut) return;
    if (_currentIndex != _tabHome) {
      _exitTimer?.cancel();
      _selectTab(_tabHome);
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
        content: TrText(message),
        backgroundColor: error ? Colors.red.shade700 : _darkGreen,
        behavior: SnackBarBehavior.floating,
        action: action,
      ));
  }

  Future<void> _openListingSheet(FarmerListingModel item, {CropSection section = CropSection.overview}) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      // Back, X or a tap outside closes it, asking first about unsaved edits;
      // a swipe would drop them silently.
      enableDrag: false,
      // Light grey, so the white cards inside stand out like on the pages.
      backgroundColor: AppColors.page,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      // Pull down from the crop's name to close; lower down, a pull refreshes.
      builder: (ctx) => PullDownToClose(
        within: 100,
        child: FarmerCropDetailSheet(
          listing: item,
          onRefreshNeeded: _loadListings,
          initialSection: section,
        ),
      ),
    );
    if (!mounted) return;
    // Harvest dates may have been set in the sheet. Saving them reloads the
    // list, which carries the calendar; ask only when it didn't.
    if (item.calendar == null) _refreshCalendar(item.listingId);
  }

  Future<void> _restock(FarmerListingModel listing) async {
    final saved = await showRestockDialog(context, listing);
    if (!saved || !mounted) return;
    _showSnack(context.trf('Stock updated for {crop}.', {'crop': context.cropName(listing.title)}));
    await _loadListings();
  }

  Future<void> _showToBuyers(FarmerListingModel listing) async {
    final result = await FarmerService().updateListingWithMessage(listing.listingId, isActive: true);
    if (!mounted) return;
    if (result.success) {
      _showSnack(context.trf('{crop} is now visible to buyers.', {'crop': context.cropName(listing.title)}));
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
    // Null when closed; else what was published (e.g. a typed "Other" crop).
    final message = await showPublishListingSheet(context);

    if (message != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: TrText(message),
          backgroundColor: _primaryGreen,
          behavior: SnackBarBehavior.floating,
        ),
      );
      // The new crop belongs in the Crops tab and Expenses too. Started
      // first, so the listings sync below doesn't load them a second time.
      if (_cropOpex.hasLoaded) unawaited(_cropOpex.refresh());
      await _loadListings();
      _loadCalendars();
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
        title: const TrText('Log out?'),
        content: const TrText('You\'ll need to sign in again to manage your listings and orders.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const TrText('Log out', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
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
      FarmerOrderAutoReply.instance.reset,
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

    // Orders the farmer must answer: they lapse if nobody does, so first.
    final toAnswer = _orders.orders.where((o) => o.needsAnswer).toList();
    if (toAnswer.isNotEmpty) {
      items.add(AttentionItem(
        key: 'answer_orders',
        icon: Icons.mark_email_unread_outlined,
        color: Colors.deepOrange.shade700,
        title: toAnswer.length == 1 ? '1 order is waiting for your answer' : '{n} orders are waiting for your answer',
        values: {'n': toAnswer.length},
        subtitle: 'Accept or decline. An order nobody answers is cancelled after a while.',
        actionLabel: 'Answer',
        onAction: () async => _openOrders(toAnswer),
      ));
    }

    // Deliveries the farmer carries (Farmer delivers): mark each step.
    final toMark = _orders.orders.where((o) => o.canMarkPickedUp || o.canMarkArrived).toList();
    if (toMark.isNotEmpty) {
      items.add(AttentionItem(
        key: 'mark_deliveries',
        icon: Icons.local_shipping_outlined,
        color: const Color(0xFF0277BD),
        title: toMark.length == 1 ? '1 delivery to update' : '{n} deliveries to update',
        values: {'n': toMark.length},
        subtitle: 'Mark when you set off and when it arrives at the buyer.',
        actionLabel: 'Open',
        onAction: () async => _openOrders(toMark),
      ));
    }

    final unread = FarmerMessagesController.instance.unreadTotal;
    if (unread > 0) {
      items.add(AttentionItem(
        key: 'unread_messages',
        icon: Icons.chat_bubble_outline,
        color: _darkGreen,
        title: unread == 1 ? '1 unread message' : '{n} unread messages',
        values: {'n': unread},
        subtitle: 'Buyers and delivery companies are waiting for your reply.',
        actionLabel: 'Read',
        onAction: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => const FarmerMessagesScreen()));
        },
      ));
    }

    final newOrders = _orders.newOrders;
    // Already counted above when they wait for an answer.
    if (newOrders.isNotEmpty && toAnswer.isEmpty) {
      final first = newOrders.first;
      final buyer = first.buyerDisplayName;
      items.add(AttentionItem(
        key: 'new_orders',
        icon: Icons.shopping_bag_rounded,
        color: Colors.orange.shade800,
        title: newOrders.length == 1 ? '1 new order' : '${newOrders.length} new orders',
        subtitle: newOrders.length == 1
            ? [
                context.cropName(first.cropName),
                if (first.quantityKg != null) '${_kg.format(first.quantityKg)} kg',
                if (buyer != null) 'from $buyer',
              ].join(' • ')
            : 'Buyers reserved your produce since you last checked.',
        actionLabel: 'View',
        onAction: () async => _openOrders(newOrders),
      ));
    }

    // A listing with no stock whose calendar takes Preorders isn't sold out.
    for (final l in listings.where((l) => l.isSoldOut && _calendars[l.listingId]?.setsUpPreorders != true)) {
      items.add(AttentionItem(
        key: 'restock_${l.listingId}',
        icon: Icons.remove_shopping_cart_outlined,
        color: Colors.red.shade600,
        title: 'Sold out: {crop}',
        values: {'crop': context.cropName(l.title)},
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
        title: 'Low stock: {crop}',
        values: {'crop': context.cropName(l.title)},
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
        title: 'Hidden: {crop}',
        values: {'crop': context.cropName(l.title)},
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
        title: 'No harvest dates: {crop}',
        values: {'crop': context.cropName(l.title)},
        subtitle: 'Set them so buyers see whether it\'s Ready or still Growing.',
        actionLabel: 'Set dates',
        onAction: () => _openListingSheet(l, section: CropSection.calendar),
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

    // Back never closes the dashboard by itself; see _onBackPressed.
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: _onBackPressed,
      child: _buildScaffold(farmerName, userData),
    );
  }

  /// See [_tabs]. Nothing until the tab is opened the first time.
  Widget _tab(int index, Widget Function() build) {
    if (index == _currentIndex) return _tabs[index] = build();
    return _tabs[index] ?? const SizedBox.shrink();
  }

  Widget _buildScaffold(String farmerName, Map<String, dynamic> userData) {
    return Scaffold(
      backgroundColor: AppColors.page,
      body: SafeArea(
        child: IndexedStack(
          index: _currentIndex,
          children: [
            _tab(_tabHome, () => _buildHomeTab(farmerName)),
            _tab(
              _tabCrops,
              () => CropsTab(
                controller: _cropOpex,
                orders: _orders,
                onAddCrop: _showPublishCropModal,
                onOpenListing: _openCropFromList,
              ),
            ),
            _tab(_tabOrders, () => FarmerOrdersTab(controller: _orders)),
            _tab(
              _tabProfile,
              () => FarmerProfileTab(
                initialUser: userData.isNotEmpty ? userData : null,
                listings: _listingsLoadedOnce ? _farmerListings : null,
                onFarmsChanged: () => _refreshAll(full: true),
                onLogout: _logout,
                onAlertSelected: _handleAlertSelected,
                ordersController: _orders,
                calendars: _calendars,
                onPublishCrop: _showPublishCropModal,
                onOpenCrops: () => _selectTab(_tabCrops),
              ),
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
                Icon(icon, color: isSelected ? _darkGreen : Colors.grey.shade700, size: 24),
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
                child: TrText(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    color: isSelected ? _darkGreen : Colors.grey.shade700,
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
            const SizedBox(height: 16),
            // A Farm without a map pin can't be listed (capstone ticket 48).
            const MapPinBanner(accent: Color(0xFF2E7D32)),
            // What to do now comes first.
            // Rebuilt when orders or unread messages change.
            ListenableBuilder(
              listenable: Listenable.merge([_orders, FarmerMessagesController.instance]),
              builder: (context, _) {
                final attention = _listingsLoadedOnce ? _attentionItems(listings) : const <AttentionItem>[];
                if (attention.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: NeedsAttentionSection(items: attention, collapsedCount: 3),
                );
              },
            ),
            _buildShortcuts(),
            const SizedBox(height: 20),
            _buildMetrics(listings),
            const SizedBox(height: 14),
            SalesSummaryCard(
              controller: _orders,
              onOpenOrders: () => _selectTab(_tabOrders),
              showsAllFarms: selectedFarm != null,
            ),
            PayoutsSummaryCard(refreshCount: _payoutsRefresh),
            if (harvests.isNotEmpty) ...[
              const SizedBox(height: 24),
              UpcomingHarvestsStrip(harvests: harvests, onOpen: _openListingSheet),
            ],
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Expanded: the title wraps instead of pushing PUBLISH off screen.
                Expanded(
                  child: TrText('My Crops & Listings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.text)),
                ),
                TextButton.icon(
                  onPressed: _showPublishCropModal,
                  icon: const Icon(Icons.add_circle, color: _primaryGreen, size: 18),
                  label: const TrText('PUBLISH', style: TextStyle(color: _primaryGreen, fontWeight: FontWeight.bold, fontSize: 12)),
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
            child: TrText(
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
              // Greeting and date on a small line, the name on its own line,
              // so the name always shows (Filipino greetings are longer).
              Text(
                '${context.tr(_greeting)} · ${DateFormat('EEE, MMM d').format(DateTime.now())}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.grey.shade700), fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 1),
              // A very long name shrinks to fit instead of being cut off.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '$farmerName!',
                  maxLines: 1,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.text),
                ),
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
    final shortcuts = <(String, IconData, VoidCallback)>[
      ('Add Crop', Icons.add_circle_outline, _showPublishCropModal),
      ('Add Farm', Icons.landscape_outlined, _addFarm),
      (
        'Expenses',
        Icons.receipt_long_outlined,
        () => Navigator.push(context, MaterialPageRoute(builder: (context) => const OpexScreen())),
      ),
      // Orders has its own tab below.
      ('Calendar', Icons.calendar_month_outlined, _openCalendar),
    ];
    final tiles = [
      for (final (label, icon, onTap) in shortcuts)
        IconLabelTile(label: label, icon: icon, onTap: onTap),
    ];

    // One row of equally tall tiles (a label may wrap to two lines).
    Widget shortcutRow(List<Widget> rowTiles) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < rowTiles.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: rowTiles[i]),
            ],
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const TrText('QUICK SHORTCUTS', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 0.8)),
        const SizedBox(height: 10),
        // Four in a row normally; with a large Font Size, two rows of two so
        // each label has room.
        if (MediaQuery.textScalerOf(context).scale(1) > 1.15) ...[
          shortcutRow(tiles.sublist(0, 2)),
          const SizedBox(height: 10),
          shortcutRow(tiles.sublist(2)),
        ] else
          shortcutRow(tiles),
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
        for (final l in listings)
          Builder(
            key: ValueKey('home-crop-${l.listingId}'),
            builder: (cardContext) => _buildCropListingCard(cardContext, l),
          ),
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
                    child: const TrText('Load more listings', style: TextStyle(fontWeight: FontWeight.bold)),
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
        color: AppColors.pale(Colors.red.shade50),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.red.shade100),
      ),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 40, color: Colors.red.shade400),
          const SizedBox(height: 12),
          TrText('Couldn\'t load your listings', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text)),
          const SizedBox(height: 6),
          TrText(message, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700))),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _isLoadingListings ? null : _retryListings,
            icon: const Icon(Icons.refresh, size: 18, color: Colors.white),
            label: const TrText('Try again', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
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
      decoration: BoxDecoration(color: AppColors.pale(Colors.amber.shade50), borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 16, color: AppColors.ink(Colors.amber.shade900)),
          const SizedBox(width: 8),
          Expanded(
            child: TrText('$message Showing your last loaded listings.', style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.amber.shade900))),
          ),
          TextButton(onPressed: _isLoadingListings ? null : _retryListings, child: const TrText('Retry')),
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
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        children: [
          const Icon(Icons.landscape_outlined, size: 36, color: _primaryGreen),
          const SizedBox(height: 10),
          TrText('No listings for $name', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.text)),
          const SizedBox(height: 6),
          TrText(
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
            child: const TrText('Show all farms', style: TextStyle(fontWeight: FontWeight.bold)),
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
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: AppColors.pale(_lightGreenBg), shape: BoxShape.circle),
            child: const Icon(Icons.eco_rounded, size: 40, color: _primaryGreen),
          ),
          const SizedBox(height: 16),
          TrText('No crops listed yet', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text)),
          const SizedBox(height: 8),
          const TrText(
            'Publish your harvest so commercial buyers can find and order it in the marketplace.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: _showPublishCropModal,
            icon: const Icon(Icons.add, size: 20, color: Colors.white),
            label: const TrText('Publish your first crop', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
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

  Widget _buildCropListingCard(BuildContext cardContext, FarmerListingModel item) {
    final calendar = _calendars[item.listingId];
    // No stock yet, but the calendar takes Preorders.
    final preorder = item.isSoldOut && (calendar?.setsUpPreorders ?? false);
    final soldOut = item.isSoldOut && !preorder;
    final Color statusColor = preorder
        ? const Color(0xFFE65100)
        : (soldOut ? Colors.red : (item.isActive ? _darkGreen : Colors.grey));
    // Short word on the closed row; the longer line shows when it opens.
    final String statusShort = preorder
        ? 'Pre-order'
        : (soldOut ? 'Sold out' : (item.isActive ? 'On sale' : 'Hidden'));
    final String statusText = preorder
        ? (item.isActive ? 'Buyers can order before harvest' : 'Hidden from buyers')
        : (soldOut ? 'No stock left' : (item.isActive ? 'Visible to buyers' : 'Hidden from buyers'));
    final IconData statusIcon = preorder
        ? Icons.schedule_rounded
        : (soldOut ? Icons.remove_shopping_cart_outlined : (item.isActive ? Icons.visibility : Icons.visibility_off));
    final timing = calendar == null ? null : harvestTimingOf(calendar);
    final open = _openCropId == item.listingId;
    final farmLine = [
      ?farmLabelOf(item),
      if (item.batchNumber != null && item.batchNumber!.isNotEmpty) item.batchNumber!,
    ].join(' • ');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: open ? _primaryGreen.withValues(alpha: 0.5) : Colors.grey.shade200),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 8, offset: const Offset(0, 2)),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The closed row: photo, name, status word, price. Tap to open.
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                setState(() => _openCropId = open ? null : item.listingId);
                if (!open) keepDropdownInView(cardContext);
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                child: Row(
                  children: [
                    _buildListingThumbnail(item),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.cropName(item.title),
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.text),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Icon(statusIcon, size: 14, color: statusColor),
                              const SizedBox(width: 4),
                              Flexible(
                                child: TrText(
                                  statusShort,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: statusColor),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: TrText(
                                  '${_kg.format(item.availableStockKg)} kg',
                                  maxLines: 1,
                                  style: TextStyle(fontSize: 12, color: soldOut ? Colors.red : AppColors.textMuted),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        TrText(
                          _pesoCents.format(item.pricePerKg),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: _primaryGreen),
                        ),
                        const TrText('/ kg', style: TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                    AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(Icons.expand_more, color: _primaryGreen),
                    ),
                  ],
                ),
              ),
            ),
            // Requests waiting for an answer stay visible even when closed.
            ListenableBuilder(
              listenable: _orders,
              builder: (context, _) {
                final requested = _orders.requestedKgFor(item.cropId);
                if (requested <= 0) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.fromLTRB(76, 0, 12, 10),
                  child: TrText(
                    '{kg} kg requested, waiting for your answer',
                    values: {'kg': _kg.format(requested)},
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFFE65100)),
                  ),
                );
              },
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              alignment: Alignment.topCenter,
              child: !open
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Divider(height: 1),
                          const SizedBox(height: 10),
                          if (farmLine.isNotEmpty) CropDetailLine(Icons.agriculture_outlined, farmLine),
                          CropDetailLine(statusIcon, statusText, color: statusColor),
                          CropDetailLine(
                            Icons.inventory_2_outlined,
                            '${_kg.format(item.availableStockKg)} kg available',
                            color: soldOut ? Colors.red : null,
                          ),
                          if (timing != null)
                            CropDetailLine(Icons.event_outlined, timing.label, color: AppColors.ink(Colors.orange.shade800)),
                          CropDetailLine(
                            Icons.photo_library_outlined,
                            item.stagePhotos.isEmpty ? 'No growth photos yet' : '${item.stagePhotos.length} growth photo(s)',
                          ),
                          const SizedBox(height: 8),
                          // Straight to a part of the crop sheet.
                          CropActionButtons(onOpen: (section) => _openListingSheet(item, section: section)),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListingThumbnail(FarmerListingModel item) {
    final crop = item.cropIcon;
    final emoji = Center(child: TrText(crop.emoji, style: const TextStyle(fontSize: 28)));
    return Container(
      width: 52,
      height: 52,
      // Same crop tint as on the buyer side, so a crop looks the same everywhere.
      decoration: BoxDecoration(color: crop.color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: (item.imageUrl != null && item.imageUrl!.startsWith('http'))
          ? Image(image: StableNetworkImage(item.imageUrl!), fit: BoxFit.cover, errorBuilder: (_, _, _) => emoji)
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
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TrText(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 0.8)),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: TrText(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: valueColor)),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(20)),
            child: TrText(
              badgeText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: badgeColor),
            ),
          ),
        ],
      ),
    );
  }
}
