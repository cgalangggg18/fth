import 'dart:io' show File;
import 'package:flutter/material.dart';
import '../../utils/crop_photos.dart';
import '../../widgets/app_header.dart';
import '../../widgets/profile_card.dart';
import '../../widgets/freshness_chip.dart';
import '../../widgets/map_pin_banner.dart';
import '../ratings/rate_orders_screen.dart' show RatingSummaryLine;
import 'package:farmm/theme/app_theme.dart';
import 'package:image_picker/image_picker.dart';
import '../../services/auth_service.dart';
import '../../services/delivery_proof.dart';
import '../../services/logistics_service.dart';
import 'logistics_common.dart';
import '../../widgets/order_action_note.dart';
import 'job_filters.dart';
import '../../widgets/delivery_qr.dart';
import '../../widgets/drop_section.dart' show DropArrow, DropCard;
import 'route_plan_screen.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../localization/app_phrases.dart';
import 'logistics_navigation.dart';
import '../../widgets/arrival_photo_dialog.dart';
import '../../widgets/needs_attention.dart';
import '../../widgets/order_search_bar.dart';
import '../../widgets/chat/chat_widgets.dart' show ChatRoleStyle;
import '../../widgets/more_info.dart';
import '../../widgets/order_number_badge.dart';

// Deliveries tab: Open Deliveries (v3, accepted by the farmer, no company
// yet) to choose, and this company's deliveries. Deliveries waiting for a
// trip are ticked and put on one Carrier (a Driver with a vehicle). A chosen
// v3 Delivery is marked Picked Up, then Arrived with a photo, or given back
// before pickup.
//
// Trips tab: a v3 trip moves by itself (in transit at the first pickup,
// completed when every delivery has arrived). Old trips are started and
// completed by hand.

class LogisticsDeliveriesTab extends StatefulWidget {
  /// Opens the Vehicles tab (when there is no vehicle to plan a trip with).
  final VoidCallback onOpenVehicles;

  /// Opens the Trips tab after a trip was created.
  final VoidCallback onOpenTrips;

  /// Opens the Messages tab (from "unread messages").
  final VoidCallback? onOpenMessages;

  const LogisticsDeliveriesTab({
    super.key,
    required this.onOpenVehicles,
    required this.onOpenTrips,
    this.onOpenMessages,
  });

  @override
  State<LogisticsDeliveriesTab> createState() => _LogisticsDeliveriesTabState();
}

class _LogisticsDeliveriesTabState extends State<LogisticsDeliveriesTab> {
  final LogisticsController _data = LogisticsController.instance;

  /// Job selection preferences for open deliveries (saved per account).
  JobFilters _jobs = const JobFilters();

  @override
  void initState() {
    super.initState();
    JobFilters.load().then((saved) {
      if (!mounted) return;
      setState(() => _jobs = saved);
      _applyServerFilters(saved);
    });
  }

  /// Straight-line km filters are worked out by the server: load the list
  /// again when they change.
  void _applyServerFilters(JobFilters f) {
    if (_data.openQuery == f.serverQuery) return;
    _data.openQuery = f.serverQuery;
    _data.refresh();
  }

  /// Chooses a whole Consolidation Group (all of its Deliveries or none).
  Future<void> _chooseGroup(ConsolidationGroup g) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: TrText(
          'Choose all {n} deliveries?',
          values: {'n': g.orderIds.length},
        ),
        content: TrText(
          'They go to {to}. You can give each one back on its own later.',
          values: {'to': g.dropoffArea ?? '—'},
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: LogisticsColors.dark, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const TrText('Choose all'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy.addAll(g.orderIds));
    final result = await LogisticsService.instance.chooseGroup(g.orderIds);
    if (!mounted) return;
    setState(() => _busy.removeAll(g.orderIds));
    if (result.authExpired) AuthService.sessionExpired.value = true;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: TrText(result.success ? 'Chosen. They are now under Waiting for a trip.' : result.message),
    ));
    await _data.refresh();
  }

  double? get _biggestTruckKg {
    double? best;
    for (final v in _data.vehicles) {
      final kg = v.maxWeightKg;
      if (kg != null && (best == null || kg > best)) best = kg;
    }
    return best;
  }

  /// Search words and delivery days. The counts and "Needs attention"
  /// always count everything; the lists below show only the matches.
  final TextEditingController _search = TextEditingController();
  String _query = '';
  DateTimeRange? _dates;
  bool get _searching => _query.isNotEmpty || _dates != null;

  /// The one open card ('open-12' or 'own-12'). Until a card is tapped, it
  /// is the first delivery on a trip.
  String? _openCard;
  bool _choseCard = false;

  Widget _drop(String key, String? openKey, Widget Function(bool open) card) => DropCard(
        key: ValueKey(key),
        open: key == openKey,
        onToggle: () => setState(() {
          _choseCard = true;
          _openCard = key == openKey ? null : key;
        }),
        child: card(key == openKey),
      );

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static List<String?> _placeWords(LogisticsAddress? a) => [a?.street, a?.barangay, a?.city, a?.province];

  bool _shows(LogisticsDelivery d) =>
      inDateRange(d.deliveryDate, _dates) &&
      matchesAllWords(_query, [
        'order #${d.orderId}',
        '#${d.orderId}',
        d.cropName,
        d.status.replaceAll('_', ' '),
        ..._placeWords(d.pickup),
        ..._placeWords(d.destination),
      ]);

  bool _showsOpen(OpenDelivery o) =>
      inDateRange(o.pickupDate, _dates) &&
      matchesAllWords(_query, ['order #${o.orderId}', '#${o.orderId}', o.cropName, o.pickupArea, o.dropoffArea]);

  /// Ticked orders, in the order they were ticked (= drop-off order).
  final List<int> _selected = [];

  double _selectedKg() {
    double kg = 0;
    for (final id in _selected) {
      kg += _data.deliveryById(id)?.quantityKg ?? 0;
    }
    return kg;
  }

  void _toggle(LogisticsDelivery d) {
    if (!_selected.contains(d.orderId) && _selected.isNotEmpty) {
      final first = _data.deliveryById(_selected.first);
      if (first != null && first.isV3 != d.isV3) {
        _snack('New (v3) deliveries and older orders go on separate trips.');
        return;
      }
    }
    setState(() {
      if (!_selected.remove(d.orderId)) _selected.add(d.orderId);
    });
  }

  /// Order numbers with a request on its way.
  final Set<int> _busy = {};

  // Sections that "Needs attention" scrolls to.
  final GlobalKey _openKey = GlobalKey();
  final GlobalKey _waitingKey = GlobalKey();
  final GlobalKey _onTripKey = GlobalKey();

  Future<void> _scrollTo(GlobalKey key) async {
    final target = key.currentContext;
    if (target == null) return;
    await Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 350), alignment: 0.05);
  }

  /// What the company should do now, each one tap away.
  List<AttentionItem> _attention(List<LogisticsDelivery> waiting, List<LogisticsDelivery> onTrip) {
    final items = <AttentionItem>[];
    final open = _data.openDeliveries.length;
    final toPickUp = onTrip.where((d) => d.canMarkPickedUp).length;
    final toArrive = onTrip.where((d) => d.canMarkArrived).length;
    if (toPickUp > 0) {
      items.add(AttentionItem(
        key: 'pickup',
        icon: Icons.inventory_2_outlined,
        color: LogisticsColors.dark,
        title: toPickUp == 1 ? '1 delivery to pick up at the farm' : '{n} deliveries to pick up at the farm',
        values: {'n': toPickUp},
        subtitle: 'Tap "Picked up at the farm" when it is on the truck.',
        actionLabel: 'Show',
        onAction: () => _scrollTo(_onTripKey),
      ));
    }
    if (toArrive > 0) {
      items.add(AttentionItem(
        key: 'arrive',
        icon: Icons.photo_camera_outlined,
        color: LogisticsColors.dark,
        title: toArrive == 1 ? '1 delivery on the way' : '{n} deliveries on the way',
        values: {'n': toArrive},
        subtitle: 'At the buyer, tap "Arrived" and take a photo, so the buyer can pay.',
        actionLabel: 'Show',
        onAction: () => _scrollTo(_onTripKey),
      ));
    }
    if (waiting.isNotEmpty) {
      items.add(AttentionItem(
        key: 'plan',
        icon: Icons.route_outlined,
        color: Colors.deepOrange.shade700,
        title: waiting.length == 1 ? '1 delivery needs a trip' : '{n} deliveries need a trip',
        values: {'n': waiting.length},
        subtitle: 'Tick them and plan a trip with a driver and a vehicle.',
        actionLabel: 'Show',
        onAction: () => _scrollTo(_waitingKey),
      ));
    }
    if (open > 0) {
      items.add(AttentionItem(
        key: 'open',
        icon: Icons.add_task,
        color: LogisticsColors.dark,
        title: open == 1 ? '1 open delivery to choose' : '{n} open deliveries to choose',
        values: {'n': open},
        subtitle: 'Farmers accepted these orders. Choose the ones you can carry.',
        actionLabel: 'Show',
        onAction: () => _scrollTo(_openKey),
      ));
    }
    final unread = LogisticsMessagesController.instance.unreadTotal;
    final openMessages = widget.onOpenMessages;
    if (unread > 0 && openMessages != null) {
      items.add(AttentionItem(
        key: 'unread',
        icon: Icons.chat_bubble_outline,
        color: LogisticsColors.dark,
        title: unread == 1 ? '1 unread message' : '{n} unread messages',
        values: {'n': unread},
        subtitle: 'Farmers and buyers are waiting for your reply.',
        actionLabel: 'Read',
        onAction: () async => openMessages(),
      ));
    }
    return items;
  }

  void _snack(String text, {bool error = false, Map<String, Object?> values = const {}}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: TrText(text, values: values),
        backgroundColor: error ? Colors.red.shade700 : null,
      ));
  }

  /// Runs [request] for order [orderId], then reloads everything. [done]
  /// may use {id} for the order number.
  /// [noSignal] replaces the error when the phone had no signal. Returns the
  /// server's answer (null when this order was already busy).
  Future<LogisticsResult<Object?>?> _run(
    int orderId,
    Future<LogisticsResult<Object?>> Function() request,
    String done, {
    String? noSignal,
  }) async {
    if (_busy.contains(orderId)) return null;
    setState(() => _busy.add(orderId));
    final result = await request();
    if (!mounted) return result;
    setState(() => _busy.remove(orderId));
    if (result.authExpired) AuthService.sessionExpired.value = true;
    final problem = result.unreachable && noSignal != null ? noSignal : result.message;
    _snack(result.success ? done : problem, error: !result.success, values: {'id': orderId});
    await _data.refresh();
    return result;
  }

  Future<void> _choose(OpenDelivery d) async {
    // Ratings are due: the server's answer opens the rating screen, so there
    // is nothing to confirm yet.
    final rateFirst = d.actions?['choose']?.waitsForRatings ?? false;
    final ok = rateFirst ? true : await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: TrText('Carry order #{id}?', values: {'id': d.orderId}),
        content: TrText(
          'It becomes yours to carry: pick it up at the farm on the pickup date and bring it to the buyer. '
          'You can give it back for free until the day before the pickup date.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Not now')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: LogisticsColors.dark, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const TrText('Choose it'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(
      d.orderId,
      () => LogisticsService.instance.chooseDelivery(d.orderId),
      'Order #{id} is yours. Tick it under "Waiting for a trip" to plan the trip.',
    );
  }

  Future<void> _release(LogisticsDelivery d) async {
    final strike = d.releaseGivesStrike();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: TrText('Give back order #{id}?', values: {'id': d.orderId}),
        content: TrText(
          strike
              ? 'It is less than 24 hours before the pickup date, so giving it back now adds a Violation to your company. '
                  'Other companies can then choose it.'
              : 'It goes back to the open deliveries for other companies. This is free until the day before the pickup date.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Keep it')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade600, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const TrText('Give it back'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(d.orderId, () => LogisticsService.instance.releaseDelivery(d.orderId), 'Order #{id} was given back.');
  }

  Future<void> _photo(LogisticsDelivery d) async {
    setState(() => _busy.add(d.orderId));
    final result = await LogisticsService.instance.arrivalPhotoUrl(d.orderId);
    if (!mounted) return;
    setState(() => _busy.remove(d.orderId));
    final url = result.data;
    if (!result.success || url == null) {
      if (result.authExpired) AuthService.sessionExpired.value = true;
      _snack(result.message, error: true);
      return;
    }
    await showArrivalPhotoDialog(context, orderId: d.orderId, url: url, accent: LogisticsColors.dark);
  }

  Future<void> _pickedUp(LogisticsDelivery d) async {
    // The farmer's pickup QR first: the right order from the right farm.
    // A scan that couldn't be sent (no signal at the farm) still counts.
    if (await DeliveryProof.load(d.orderId, atFarm: true) == null) {
      if (!mounted) return;
      final matched = await scanPickupQr(context, orderId: d.orderId, accent: LogisticsColors.dark);
      if (!matched) return;
      await DeliveryProof.save(d.orderId, atFarm: true);
      if (mounted) _snack('QR matches Order #{id}.', values: {'id': d.orderId});
    }
    if (!mounted) return;
    final result = await _run(
      d.orderId,
      () => LogisticsService.instance.markPickedUp(d.orderId),
      'Order #{id} picked up. The buyer was told it is on its way.',
      noSignal: 'No signal. The QR scan is saved. Tap "Picked up at the farm" again when you have signal, no need to scan again.',
    );
    if (result != null && result.success) await DeliveryProof.forget(d.orderId, atFarm: true);
  }

  Future<void> _arrived(LogisticsDelivery d) async {
    // Order receipt QR first: the right order at the right buyer.
    // A scan and photo that couldn't be sent (no signal) still count.
    final saved = await DeliveryProof.load(d.orderId, atFarm: false);
    final savedPhoto = saved?.photoPath;
    if (savedPhoto != null && File(savedPhoto).existsSync()) return _sendArrived(d, savedPhoto);
    if (saved == null) {
      if (!mounted) return;
      final matched = await scanDeliveryQr(context, orderId: d.orderId, accent: LogisticsColors.dark);
      if (!matched) return;
      await DeliveryProof.save(d.orderId, atFarm: false);
      if (mounted) _snack('QR matches Order #{id}.', values: {'id': d.orderId});
    }
    if (!mounted) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TrText(
                'Take a photo of the produce at the buyer\'s place. The buyer sees it, then pays in the app.',
                style: TextStyle(fontSize: 13, color: AppColors.textMuted),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: LogisticsColors.dark),
              title: const TrText('Take a photo'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: LogisticsColors.dark),
              title: const TrText('Choose from gallery'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    XFile? photo;
    try {
      photo = await ImagePicker().pickImage(source: source, maxWidth: 1600, imageQuality: 80);
    } catch (_) {
      if (mounted) _snack('Couldn\'t open the camera or photos. Check the app\'s permissions.', error: true);
      return;
    }
    if (photo == null || !mounted) return;
    await _sendArrived(d, photo.path);
  }

  Future<void> _sendArrived(LogisticsDelivery d, String photoPath) async {
    await DeliveryProof.save(d.orderId, atFarm: false, photoPath: photoPath);
    if (!mounted) return;
    final result = await _run(
      d.orderId,
      () => LogisticsService.instance.markArrived(d.orderId, photoPath),
      'Order #{id} arrived. The buyer was asked to pay.',
      noSignal: 'No signal. The QR scan and photo are saved. Tap "Arrived at the buyer" again when you have signal.',
    );
    if (result == null || result.unreachable) return;
    if (result.success) {
      await DeliveryProof.forget(d.orderId, atFarm: false);
    } else {
      // The server refused it (e.g. the photo): keep the scan, take a new photo.
      await DeliveryProof.save(d.orderId, atFarm: false);
    }
  }

  /// Plans the route of the ticked orders first (when they have map pins),
  /// then asks for the driver and vehicle. [vehicleId]: the truck a
  /// suggested load was sized for.
  Future<void> _createTrip({int? vehicleId}) async {
    final ticked = [for (final id in _selected) ?_data.deliveryById(id)];
    var orderIds = List.of(_selected);
    var pickupIds = <int>[];
    DateTime? eta;
    if (ticked.any((d) => planDeliveryOf(d).hasPins)) {
      final plan = await Navigator.push<RoutePlanResult>(
        context,
        MaterialPageRoute(builder: (_) => RoutePlanScreen(deliveries: ticked)),
      );
      if (plan == null || !mounted) return;
      orderIds = plan.orderIds;
      pickupIds = plan.pickupOrderIds;
      eta = plan.eta;
      // Show the planned drop-off numbers on the cards too.
      setState(() {
        _selected
          ..clear()
          ..addAll(orderIds);
      });
    }
    final trip = await showModalBottomSheet<LogisticsTrip>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _CreateTripSheet(
        orderIds: orderIds,
        totalKg: _selectedKg(),
        v3: _data.deliveryById(orderIds.first)?.isV3 ?? false,
        onOpenVehicles: widget.onOpenVehicles,
        initialEta: eta,
        initialVehicleId: vehicleId,
      ),
    );
    if (trip == null || !mounted) return;
    setState(_selected.clear);
    // The planned farm order is the company's own stop order (ticket 31).
    if (trip.isV3 && pickupIds.isNotEmpty) {
      final pickups = [for (final id in pickupIds) if (trip.orderIds.contains(id)) id];
      for (final id in trip.orderIds) {
        if (!pickups.contains(id)) pickups.add(id);
      }
      final saved = await LogisticsService.instance.saveStops(trip.tripId, pickupOrderIds: pickups);
      if (!saved.success) debugPrint('Saving the stop order failed: ${saved.message}');
    }
    await _data.refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: TrText(trip.isV3
            ? 'Trip #${trip.tripId} planned. Mark each delivery Picked up at the farm; the trip then shows In transit.'
            : 'Trip #${trip.tripId} planned with ${trip.orderIds.length} '
                'order${trip.orderIds.length == 1 ? '' : 's'}. Start it from Trips when you leave.'),
        action: SnackBarAction(label: 'Trips', onPressed: widget.onOpenTrips),
      ));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _data,
      builder: (context, _) {
        // Ticked orders that went on a trip or were cancelled meanwhile.
        _selected.removeWhere((id) => !(_data.deliveryById(id)?.isWaiting ?? false));
        final waiting = _data.waiting;
        final onTrip = _data.onTrip;
        final delivered = _data.delivered;
        final next = onTrip.where(_shows).firstOrNull;
        final openKey = _choseCard ? _openCard : (next == null ? null : 'own-${next.orderId}');

        return Scaffold(
          backgroundColor: AppColors.page,
          appBar: logisticsAppBar(
            title: 'Deliveries',
            flat: true,
            subtitle: logisticsCompanyName() ?? 'Orders for your company',
            actions: [
              LogisticsHeaderButton(
                icon: Icons.refresh_rounded,
                tooltip: 'Refresh',
                onPressed: _data.loading ? null : _data.refresh,
              ),
            ],
          ),
          body: RefreshIndicator(
            color: LogisticsColors.dark,
            onRefresh: _data.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 120),
              // Keeps the sections built, so "Needs attention" can scroll to them.
              cacheExtent: 6000,
              children: [
                _CountsRow(waiting: waiting.length, onTrip: onTrip.length, delivered: delivered.length),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                if (!_data.hasLoaded && _data.loading)
                  const Padding(
                    padding: EdgeInsets.only(top: 80),
                    child: Center(child: CircularProgressIndicator(color: LogisticsColors.dark)),
                  )
                else ...[
                  if (_data.error != null) _ErrorBanner(message: _data.error!, onRetry: _data.refresh),
                  // The distance filters wait for the company's map pin (ticket 48).
                  const MapPinBanner(accent: LogisticsColors.dark),
                  ListenableBuilder(
                    listenable: LogisticsMessagesController.instance,
                    builder: (context, _) {
                      final attention = _attention(waiting, onTrip);
                      if (attention.isEmpty) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: NeedsAttentionSection(items: attention, collapsedCount: 3, accent: LogisticsColors.dark),
                      );
                    },
                  ),
                  if (_data.deliveries.length + _data.openDeliveries.length > 1) ...[
                    OrderSearchBar(
                      controller: _search,
                      hint: 'Search order #, crop or town',
                      accent: LogisticsColors.dark,
                      dateLabel: 'Delivery date',
                      onChanged: (value) => setState(() => _query = value),
                      dates: _dates,
                      onDatesChanged: (range) => setState(() => _dates = range),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_searching &&
                      !_data.openDeliveries.any(_showsOpen) &&
                      !waiting.any(_shows) &&
                      !onTrip.any(_shows) &&
                      !delivered.any(_shows))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Column(
                        children: [
                          const TrText(
                            'No deliveries match your search.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                          TextButton(
                            onPressed: () => setState(() {
                              _search.clear();
                              _query = '';
                              _dates = null;
                            }),
                            child: const TrText('Show all deliveries', style: TextStyle(color: LogisticsColors.dark)),
                          ),
                        ],
                      ),
                    ),
                  if (_data.deliveries.isEmpty && _data.openDeliveries.isEmpty)
                    const EmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: 'No deliveries yet',
                      message: 'When a farmer accepts an order, it shows up here as an open delivery for you to choose. '
                          'Pull down to check again.',
                    ),
                  if (_data.openDeliveries.any(_showsOpen)) ...[
                    _SectionTitle('Open deliveries', hint: 'Accepted orders no company has chosen yet.', key: _openKey),
                    Builder(builder: (context) {
                      final matching = _data.openDeliveries.where(_showsOpen).toList();
                      final today = DateTime.now();
                      final jobs = _jobs.sorted(
                        matching.where((o) => _jobs.shows(o, today: today, biggestTruckKg: _biggestTruckKg)),
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          JobFiltersBar(
                            filters: _jobs,
                            shown: jobs.length,
                            total: matching.length,
                            biggestTruckKg: _biggestTruckKg,
                            onChanged: (f) {
                              setState(() => _jobs = f);
                              f.save();
                              _applyServerFilters(f);
                            },
                          ),
                          if (jobs.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: TrText(
                                'No open deliveries match your filters.',
                                style: TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w600),
                              ),
                            ),
                          for (final o in jobs)
                            _drop(
                              'open-${o.orderId}',
                              openKey,
                              (open) => _OpenDeliveryCard(
                                delivery: o,
                                open: open,
                                busy: _busy.contains(o.orderId),
                                onChoose: () => _choose(o),
                              ),
                            ),
                        ],
                      );
                    }),
                  ],
                  if (!_searching && _data.groups.isNotEmpty)
                    _ReadyLoads(
                      groups: _data.groups,
                      busy: _busy,
                      onChoose: _chooseGroup,
                    ),
                  if (waiting.any(_shows)) ...[
                    _SectionTitle('Waiting for a trip', hint: 'Tick the circle of the orders to put on one vehicle.', key: _waitingKey),
                    for (final d in waiting.where(_shows))
                      _drop('own-${d.orderId}', openKey, (open) => _DeliveryCard(
                        delivery: d,
                        open: open,
                        selected: _selected.contains(d.orderId),
                        stopNumber: _selected.contains(d.orderId) ? _selected.indexOf(d.orderId) + 1 : null,
                        onToggle: () => _toggle(d),
                        busy: _busy.contains(d.orderId),
                        onRelease: d.canRelease ? () => _release(d) : null,
                      )),
                  ],
                  if (onTrip.any(_shows)) ...[
                    _SectionTitle('On a trip', key: _onTripKey),
                    for (final d in onTrip.where(_shows))
                      _drop('own-${d.orderId}', openKey, (open) => _DeliveryCard(
                        delivery: d,
                        open: open,
                        busy: _busy.contains(d.orderId),
                        onRelease: d.canRelease ? () => _release(d) : null,
                        onPickedUp: d.canMarkPickedUp ? () => _pickedUp(d) : null,
                        onArrived: d.canMarkArrived ? () => _arrived(d) : null,
                      )),
                  ],
                  if (delivered.any(_shows)) ...[
                    const _SectionTitle('Delivered'),
                    // The newest 20, or every match while searching.
                    for (final d in delivered.reversed.where(_shows).take(_searching ? delivered.length : 20))
                      _drop('own-${d.orderId}', openKey, (open) => _DeliveryCard(
                        delivery: d,
                        open: open,
                        busy: _busy.contains(d.orderId),
                        onPhoto: d.isV3 && d.status == 'arrived' ? () => _photo(d) : null,
                      )),
                  ],
                ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: _selected.isEmpty
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: ElevatedButton.icon(
                      onPressed: _createTrip,
                      icon: const Icon(Icons.local_shipping),
                      label: TrText(
                        'Plan a trip: ${_selected.length} order${_selected.length == 1 ? '' : 's'} • ${formatKg(_selectedKg())}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: LogisticsColors.dark,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(48, 52),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}

/// Ready Loads (capstone tickets 10, 11 and 34): Open Deliveries FTH
/// suggests carrying together (same drop-off town, pickups in one province
/// within a few days). A group is a Ready Load once it reaches Staff's
/// Weight Threshold for its province; one under it can still be chosen.
class _ReadyLoads extends StatelessWidget {
  final List<ConsolidationGroup> groups;
  final Set<int> busy;
  final ValueChanged<ConsolidationGroup> onChoose;

  const _ReadyLoads({required this.groups, required this.busy, required this.onChoose});

  @override
  Widget build(BuildContext context) {
    final dates = DateFormat('MMM d');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle(
          'Ready loads',
          hint: 'Open deliveries FTH suggests carrying together: same drop-off town, pickups in one province within a few days.',
        ),
        for (final g in groups.take(6))
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: AppTheme.cardBox(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TrText(
                      '{n} deliveries • {kg}',
                      values: {'n': g.orderIds.length, 'kg': formatKg(g.totalKg)},
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: g.ready ? LogisticsColors.light : const Color(0xFFFFF8E1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: TrText(
                        g.ready ? 'Ready load' : 'Needs {kg} more',
                        values: {'kg': formatKg(g.kgToThreshold)},
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: g.ready ? LogisticsColors.dark : const Color(0xFFA33B00),
                        ),
                      ),
                    ),
                    if (g.openToSharedPickup)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: LogisticsColors.light, borderRadius: BorderRadius.circular(20)),
                        child: const TrText(
                          'Farmer open to shared pickup',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: LogisticsColors.dark),
                        ),
                      ),
                  ],
                ),
                if (g.thresholdKg != null && g.thresholdKg! > 0) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (g.totalKg / g.thresholdKg!).clamp(0.0, 1.0),
                      minHeight: 6,
                      backgroundColor: AppColors.line,
                      color: g.ready ? LogisticsColors.dark : const Color(0xFFF9A825),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TrText(
                    '{kg} of the {threshold} weight threshold',
                    values: {'kg': formatKg(g.totalKg), 'threshold': formatKg(g.thresholdKg!)},
                    style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                  ),
                ],
                const SizedBox(height: 6),
                IconLine(
                  icon: Icons.agriculture_outlined,
                  text: 'Pickup: ${g.pickupAreas.isEmpty ? '—' : g.pickupAreas.join(' • ')}',
                ),
                IconLine(icon: Icons.storefront_outlined, text: 'Drop-off: ${g.dropoffArea ?? '—'}'),
                if (g.pickupFrom != null)
                  IconLine(
                    icon: Icons.event_outlined,
                    text: g.pickupFrom == g.pickupTo || g.pickupTo == null
                        ? 'Pickup ${dates.format(g.pickupFrom!)}'
                        : 'Pickups ${dates.format(g.pickupFrom!)} to ${dates.format(g.pickupTo!)} (estimate)',
                  ),
                IconLine(icon: Icons.payments_outlined, text: 'Delivery fees ${formatPeso(g.totalDeliveryFee)}'),
                _FitsLine(fits: g.fitsVehicles),
                Text(
                  g.orderIds.map((id) => '#$id').join(', '),
                  style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: ElevatedButton.icon(
                    onPressed: g.orderIds.any(busy.contains) ? null : () => onChoose(g),
                    icon: const Icon(Icons.add_task, size: 20),
                    label: TrText('Choose all {n}', values: {'n': g.orderIds.length}),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: LogisticsColors.dark,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(48, 44),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// "Fits your Isuzu Elf: 100 of 2,000 kg", or that it fits none of the
/// company's Vehicles (it can still be chosen).
class _FitsLine extends StatelessWidget {
  final List<VehicleFit>? fits;

  const _FitsLine({required this.fits});

  @override
  Widget build(BuildContext context) {
    final list = fits;
    if (list == null) return const SizedBox.shrink();
    if (list.isEmpty) {
      return const IconLine(icon: Icons.warning_amber_rounded, text: 'Too heavy for your vehicles');
    }
    final f = list.first;
    return IconLine(
      icon: Icons.local_shipping_outlined,
      text: 'Fits your ${f.name}: ${formatKg(f.loadKg)} of ${formatKg(f.capacityKg)}',
    );
  }
}

class _CountsRow extends StatelessWidget {
  final int waiting;
  final int onTrip;
  final int delivered;

  const _CountsRow({required this.waiting, required this.onTrip, required this.delivered});

  @override
  Widget build(BuildContext context) {
    return HeaderOverlap(
      child: StatStrip(
        boxed: false,
        items: [
          (value: '$waiting', label: 'Waiting', onTap: null),
          (value: '$onTrip', label: 'On a trip', onTap: null),
          (value: '$delivered', label: 'Delivered', onTap: null),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  final String? hint;

  const _SectionTitle(this.text, {this.hint, super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
      child: SectionTitle(text, subtitle: hint),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorBanner({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.pale(Colors.red.shade50),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.red.shade100),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: AppColors.ink(Colors.red.shade700), size: 20),
          const SizedBox(width: 8),
          Expanded(child: TrText(message, style: TextStyle(color: AppColors.ink(Colors.red.shade800), fontSize: 13))),
          TextButton(onPressed: onRetry, child: const TrText('Retry')),
        ],
      ),
    );
  }
}

class _DeliveryCard extends StatelessWidget {
  final LogisticsDelivery delivery;
  final bool selected;

  /// Drop-off number when ticked.
  final int? stopNumber;
  final VoidCallback? onToggle;

  /// v3 actions; null hides the button.
  final bool busy;
  final VoidCallback? onRelease;
  final VoidCallback? onPickedUp;
  final VoidCallback? onArrived;
  final VoidCallback? onPhoto;

  /// Closed, only the order, status and pickup date show.
  final bool open;

  const _DeliveryCard({
    required this.delivery,
    required this.open,
    this.selected = false,
    this.stopNumber,
    this.onToggle,
    this.busy = false,
    this.onRelease,
    this.onPickedUp,
    this.onArrived,
    this.onPhoto,
  });

  @override
  Widget build(BuildContext context) {
    final d = delivery;
    final (chip, chipColor, chipBg) = d.isDelivered
        ? (d.status == 'arrived' ? 'Arrived' : 'Delivered', LogisticsColors.dark, LogisticsColors.light)
        : d.status == 'picked_up'
            ? ('Picked up', LogisticsColors.dark, LogisticsColors.light)
            : d.tripId != null
                ? ('Trip #${d.tripId}', LogisticsColors.dark, LogisticsColors.light)
                : ('Waiting', const Color(0xFFA33B00), const Color(0xFFFFF3E0));

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: AppTheme.cardBox(selected: selected ? LogisticsColors.primary : null),
      child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (onToggle != null) ...[
                    // The circle ticks the order; the rest of the card opens it.
                    IconButton(
                      onPressed: onToggle,
                      tooltip: context.tr(selected ? 'Take off the trip' : 'Put on the trip'),
                      icon: SizedBox(
                        width: 28,
                        height: 28,
                        child: selected
                            ? CircleAvatar(
                                backgroundColor: LogisticsColors.dark,
                                child: Text('$stopNumber',
                                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                              )
                            : Icon(Icons.radio_button_unchecked, size: 28, color: AppColors.textMuted),
                      ),
                    ),
                  ],
                  Expanded(
                    flex: 2,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: OrderNumberBadge(label: 'Order #${d.orderId}', color: LogisticsColors.dark),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 3,
                    child: Align(alignment: Alignment.centerRight, child: OrderStatusTag(label: chip, color: chipColor, background: chipBg)),
                  ),
                  DropArrow(open: open, color: LogisticsColors.dark),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  if (d.cropName != null) ...[
                    CropPicture(names: [d.cropName], size: 44, radius: 13),
                    const SizedBox(width: 11),
                  ],
                  Expanded(
                    child: TrText(
                      [if (d.cropName != null) context.cropName(d.cropName), formatKg(d.quantityKg)].join(' • '),
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.text),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              IconLine(
                icon: Icons.event_outlined,
                text: d.isV3 ? 'Pickup date: ${formatDay(d.deliveryDate)}' : 'Deliver by ${formatDay(d.deliveryDate)}',
                muted: d.deliveryDate == null,
              ),
              if (!open && (onPickedUp != null || onArrived != null))
                IconLine(
                  icon: Icons.touch_app_outlined,
                  text: onPickedUp != null ? 'Next: pick up at the farm' : 'Next: deliver to the buyer',
                ),
              if (open) ...[
              if (d.deliveryFee != null)
                IconLine(
                  icon: Icons.payments_outlined,
                  text: [
                    'Delivery fee ${formatPeso(d.deliveryFee!)}',
                    if (d.distanceKm != null) '${d.distanceKm!.toStringAsFixed(1)} km',
                    if (d.distanceKm != null) '© OpenStreetMap contributors',
                  ].join(' • '),
                ),
              IconLine(
                icon: Icons.agriculture_outlined,
                text: 'Pickup: ${d.pickup?.oneLine ?? 'farm address missing'}',
                muted: d.pickup == null,
              ),
              IconLine(
                icon: Icons.storefront_outlined,
                text: 'Drop-off: ${d.destination?.oneLine ?? 'buyer address missing'}',
                muted: d.destination == null,
              ),
              if (d.eta != null) EtaLine(eta: d.eta),
              if (d.freshness != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: FreshnessChip(freshness: d.freshness),
                ),
              const SizedBox(height: 4),
              if (!d.isDelivered)
                Wrap(
                  spacing: 8,
                  children: [
                    _NavigateButton(
                      label: 'Go to farm',
                      icon: Icons.agriculture_outlined,
                      stops: [if (d.pickup != null) LogisticsNavigation.place(d.pickup!)],
                    ),
                    _NavigateButton(
                      label: 'Go to buyer',
                      icon: Icons.storefront_outlined,
                      stops: [if (d.destination != null) LogisticsNavigation.place(d.destination!)],
                    ),
                  ],
                ),
              if (onPickedUp != null || onArrived != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: busy ? null : (onPickedUp ?? onArrived),
                      icon: busy
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : Icon(onPickedUp != null ? Icons.inventory_2_outlined : Icons.photo_camera_outlined),
                      label: TrText(
                        onPickedUp != null ? 'Picked up at the farm' : 'Arrived at the buyer (photo)',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: LogisticsColors.dark,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(48, 46),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                ),
              OrderActionNote(d.actions?['add_to_trip']),
              if (onRelease != null && d.giveBackFreeUntil != null)
                IconLine(
                  icon: Icons.undo,
                  text: d.releaseGivesStrike()
                      ? 'Giving it back now adds a Violation.'
                      : context.trf('Free to give back until {time}.', {
                          'time': DateFormat('MMM d, h:mm a').format(d.giveBackFreeUntil!),
                        }),
                ),
              // Wrap, not Row: with large text the buttons move to a second
              // line instead of overflowing.
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  // Each chat button in its person's role colour.
                  TextButton.icon(
                    onPressed: () => openLogisticsChat(context, d.farmerId, who: 'farmer'),
                    icon: Icon(ChatRoleStyle.farmer.icon, size: 18),
                    label: const TrText('Farmer'),
                    style: TextButton.styleFrom(
                      foregroundColor: ChatRoleStyle.farmer.color,
                      backgroundColor: ChatRoleStyle.farmer.light,
                    ),
                  ),
                  const SizedBox(width: 6),
                  TextButton.icon(
                    onPressed: () => openLogisticsChat(context, d.buyerId, who: 'buyer'),
                    icon: Icon(ChatRoleStyle.buyer.icon, size: 18),
                    label: const TrText('Buyer'),
                    style: TextButton.styleFrom(
                      foregroundColor: ChatRoleStyle.buyer.color,
                      backgroundColor: ChatRoleStyle.buyer.light,
                    ),
                  ),
                  if (onPhoto != null)
                    TextButton.icon(
                      onPressed: busy ? null : onPhoto,
                      icon: const Icon(Icons.photo_outlined, size: 18),
                      label: const TrText('Photo'),
                      style: TextButton.styleFrom(foregroundColor: LogisticsColors.dark),
                    ),
                  if (onRelease != null)
                    TextButton(
                      onPressed: busy ? null : onRelease,
                      style: TextButton.styleFrom(foregroundColor: AppColors.ink(Colors.red.shade700)),
                      child: const TrText('Give back'),
                    ),
                ],
              ),
              ],
            ],
          ),
      ),
    );
  }
}

/// An Open Delivery: where from and to (areas only until chosen), crop,
/// weight, pickup date, fee, and the buyer's record.
class _OpenDeliveryCard extends StatelessWidget {
  final OpenDelivery delivery;
  final bool busy;
  final VoidCallback onChoose;

  /// Closed, only the order, fee, date and areas show.
  final bool open;

  const _OpenDeliveryCard({required this.delivery, required this.open, required this.busy, required this.onChoose});

  @override
  Widget build(BuildContext context) {
    final d = delivery;
    final warn = (d.buyerStrikes ?? 0) > 0;
    final held = d.actions?['choose'];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OrderNumberBadge(label: 'Order #${d.orderId}', color: LogisticsColors.dark),
                    const SizedBox(height: 4),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (d.cropName != null) ...[
                          CropPicture(names: [d.cropName], size: 44, radius: 13),
                          const SizedBox(width: 11),
                        ],
                        Expanded(
                          child: TrText(
                            [if (d.cropName != null) context.cropName(d.cropName), formatKg(d.weightKg)].join(' • '),
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.text),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (d.deliveryFee != null)
                Text(
                  formatPeso(d.deliveryFee!),
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: LogisticsColors.dark),
                ),
              DropArrow(open: open, color: LogisticsColors.dark),
            ],
          ),
          const SizedBox(height: 4),
          IconLine(icon: Icons.event_outlined, text: 'Pickup date: ${formatDay(d.pickupDate)}', muted: d.pickupDate == null),
          IconLine(icon: Icons.agriculture_outlined, text: 'From: ${d.pickupArea ?? 'area not set'}', muted: d.pickupArea == null),
          IconLine(icon: Icons.storefront_outlined, text: 'To: ${d.dropoffArea ?? 'area not set'}', muted: d.dropoffArea == null),
          if (open) ...[
          if (d.distanceKm != null)
            IconLine(
              icon: Icons.route_outlined,
              text: '${d.distanceKm!.toStringAsFixed(1)} km • ${d.routeAttribution ?? '© OpenStreetMap contributors'}',
            ),
          if (d.buyerStrikes != null || d.buyerCompletedOrders != null)
            IconLine(
              icon: warn ? Icons.warning_amber_rounded : Icons.person_outline,
              text: 'Buyer record: ${d.buyerCompletedOrders ?? 0} completed orders • ${d.buyerStrikes ?? 0} violations',
            ),
          _FitsLine(fits: d.fitsVehicles),
          if (d.eta != null) EtaLine(eta: d.eta),
          if (d.freshness != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: FreshnessChip(freshness: d.freshness),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                RatingSummaryLine(summary: d.buyerRating, who: 'Buyer rating'),
                RatingSummaryLine(summary: d.farmerRating, who: 'Farmer rating'),
              ],
            ),
          ),
          OrderActionNote(held),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: busy || (held != null && !held.available && !held.waitsForRatings) ? null : onChoose,
              icon: busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.add_task),
              label: const TrText('Choose this delivery', style: TextStyle(fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: LogisticsColors.dark,
                foregroundColor: Colors.white,
                minimumSize: const Size(48, 46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
          ],
        ],
      ),
    );
  }
}

// --- Create trip ------------------------------------------------------------

class _CreateTripSheet extends StatefulWidget {
  final List<int> orderIds;
  final double totalKg;

  /// The orders are chosen v3 Deliveries (else older orders).
  final bool v3;
  final VoidCallback onOpenVehicles;

  /// From the route plan: estimated arrival, and the truck of a suggested load.
  final DateTime? initialEta;
  final int? initialVehicleId;

  const _CreateTripSheet({
    required this.orderIds,
    required this.totalKg,
    required this.v3,
    required this.onOpenVehicles,
    this.initialEta,
    this.initialVehicleId,
  });

  @override
  State<_CreateTripSheet> createState() => _CreateTripSheetState();
}

class _CreateTripSheetState extends State<_CreateTripSheet> {
  final LogisticsController _data = LogisticsController.instance;
  late int? _vehicleId = _freeVehicle(widget.initialVehicleId);
  int? _driverId;
  late DateTime? _eta = widget.initialEta;
  bool _saving = false;
  String? _error;

  /// [id] when that truck can take these orders now.
  int? _freeVehicle(int? id) {
    if (id == null) return null;
    for (final v in _data.vehicles) {
      if (v.id == id) return _problemWith(v) == null ? id : null;
    }
    return null;
  }

  /// Why [v] can't take these orders, or null when it can.
  String? _problemWith(LogisticsVehicle v) {
    final trip = _data.activeTripOf(v.id);
    if (trip != null) return 'On trip #${trip.tripId}';
    final max = v.maxWeightKg;
    if (max == null || max <= 0) return 'No weight capacity set';
    if (widget.totalKg > max) return 'Carries up to ${formatKg(max)}';
    return null;
  }

  Future<void> _pickEta() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _eta ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 60)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_eta ?? now));
    if (time == null || !mounted) return;
    setState(() => _eta = DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  Future<void> _create() async {
    final vehicleId = _vehicleId;
    final driverId = _driverId;
    if (driverId == null) {
      setState(() => _error = 'Choose a driver.');
      return;
    }
    if (vehicleId == null) {
      setState(() => _error = 'Choose a vehicle.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await LogisticsService.instance.createTrip(
      driverId: driverId,
      vehicleId: vehicleId,
      orderIds: widget.orderIds,
      v3: widget.v3,
      eta: _eta,
    );
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, result.data);
      return;
    }
    if (result.authExpired) AuthService.sessionExpired.value = true;
    setState(() {
      _saving = false;
      _error = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final vehicles = _data.vehicles;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: TrText('Plan a trip', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                    onPressed: _saving ? null : () => Navigator.pop(context),
                  ),
                ],
              ),
              TrText(
                '${widget.orderIds.length} order${widget.orderIds.length == 1 ? '' : 's'} • ${formatKg(widget.totalKg)}. '
                'Drop-offs follow the numbers you ticked: '
                '${widget.orderIds.map((id) => '#$id').join(' → ')}.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              const TrText('Driver', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (_data.drivers.isEmpty)
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onOpenVehicles();
                  },
                  icon: const Icon(Icons.person_add_alt),
                  label: const TrText('Add a driver first (Vehicles tab)'),
                  style: OutlinedButton.styleFrom(foregroundColor: LogisticsColors.dark),
                )
              else
                for (final dr in _data.drivers)
                  Builder(builder: (context) {
                    final busyTrip = _data.activeTripOfDriver(dr.id);
                    final picked = _driverId == dr.id;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: picked ? LogisticsColors.light : AppColors.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: picked ? LogisticsColors.primary : AppColors.edge),
                        ),
                        child: ListTile(
                          enabled: busyTrip == null && !_saving,
                          onTap: () => setState(() {
                            _driverId = dr.id;
                            _error = null;
                          }),
                          leading: Icon(
                            picked ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                            color: busyTrip != null ? AppColors.edge : LogisticsColors.dark,
                          ),
                          title: Text(dr.fullName),
                          subtitle: TrText(
                            busyTrip != null ? 'On trip #${busyTrip.tripId}' : 'License ${dr.licenceNumber}',
                            style: TextStyle(color: busyTrip != null ? Colors.red.shade400 : AppColors.textMuted),
                          ),
                        ),
                      ),
                    );
                  }),
              const SizedBox(height: 8),
              const TrText('Vehicle', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (vehicles.isEmpty)
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onOpenVehicles();
                  },
                  icon: const Icon(Icons.add),
                  label: const TrText('Add a vehicle first'),
                  style: OutlinedButton.styleFrom(foregroundColor: LogisticsColors.dark),
                )
              else
                for (final v in vehicles)
                  Builder(builder: (context) {
                    final problem = _problemWith(v);
                    final picked = _vehicleId == v.id;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: picked ? LogisticsColors.light : AppColors.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: picked ? LogisticsColors.primary : AppColors.edge),
                        ),
                        child: ListTile(
                          enabled: problem == null && !_saving,
                          onTap: () => setState(() {
                            _vehicleId = v.id;
                            _error = null;
                          }),
                          leading: Icon(
                            picked ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                            color: problem != null ? AppColors.edge : LogisticsColors.dark,
                          ),
                          title: TrText('${v.model} • ${v.plateNumber}'),
                          subtitle: TrText(
                            problem ??
                                'Up to ${formatKg(v.maxWeightKg)}'
                                    '${v.maxWeightKg != null && v.maxWeightKg! > 0 ? ' • ${(widget.totalKg / v.maxWeightKg! * 100).toStringAsFixed(0)}% full' : ''}'
                                    '${v.refrigerated ? ' • Refrigerated' : ''}',
                            style: TextStyle(color: problem != null ? Colors.red.shade400 : AppColors.textMuted),
                          ),
                        ),
                      ),
                    );
                  }),
              const SizedBox(height: 8),
              const TrText('Estimated arrival (optional)', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _saving ? null : _pickEta,
                icon: const Icon(Icons.schedule),
                label: TrText(_eta == null ? 'Set ETA' : formatDateTime(_eta)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: LogisticsColors.dark,
                  minimumSize: const Size(48, 46),
                  alignment: Alignment.centerLeft,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                TrText(_error!, style: TextStyle(color: AppColors.ink(Colors.red.shade700), fontSize: 13)),
              ],
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _saving || vehicles.isEmpty || _data.drivers.isEmpty ? null : _create,
                style: ElevatedButton.styleFrom(
                  backgroundColor: LogisticsColors.dark,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                    : const TrText('Create trip', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --- Trips ------------------------------------------------------------------

class LogisticsTripsTab extends StatefulWidget {
  const LogisticsTripsTab({super.key});

  @override
  State<LogisticsTripsTab> createState() => _LogisticsTripsTabState();
}

class _LogisticsTripsTabState extends State<LogisticsTripsTab> {
  final LogisticsController _data = LogisticsController.instance;

  /// Trip being started or completed right now.
  int? _busyTripId;

  /// The one open trip; the first active one until a trip is tapped.
  int? _openTrip;
  bool _choseTrip = false;

  Widget _dropTrip(LogisticsTrip t, int? openId, Widget Function(bool open) card) => DropCard(
        key: ValueKey('trip-${t.tripId}'),
        open: t.tripId == openId,
        onToggle: () => setState(() {
          _choseTrip = true;
          _openTrip = t.tripId == openId ? null : t.tripId;
        }),
        child: card(t.tripId == openId),
      );

  Future<void> _advance(LogisticsTrip trip) async {
    final completing = trip.status == TripStatus.inTransit;
    final count = trip.orderIds.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: TrText(completing ? 'Mark trip #${trip.tripId} delivered?' : 'Start trip #${trip.tripId}?'),
        content: TrText(
          completing
              ? 'All $count order${count == 1 ? '' : 's'} on this trip will be marked Delivered for the buyers. '
                  'Do this only after every drop-off is done.'
              : 'The trip will show as In transit. Its orders can no longer be cancelled by the buyers.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Not yet')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: LogisticsColors.dark, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: TrText(completing ? 'Mark delivered' : 'Start trip'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busyTripId = trip.tripId);
    final result = await LogisticsService.instance.setTripStatus(
      trip.tripId,
      completing ? TripStatus.completed : TripStatus.inTransit,
    );
    if (!mounted) return;
    setState(() => _busyTripId = null);
    if (result.authExpired) AuthService.sessionExpired.value = true;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: TrText(result.success
            ? (completing ? 'Trip #${trip.tripId} completed. The buyers see their orders as Delivered.' : 'Trip #${trip.tripId} started.')
            : result.message),
        backgroundColor: result.success ? null : Colors.red.shade700,
      ));
    await _data.refresh();
  }

  /// The server's Suggested Stop Order (capstone ticket 13): every pickup
  /// first, then the drop-offs, from road travel times. An estimate.
  Future<void> _suggestStops(LogisticsTrip trip) async {
    setState(() => _busyTripId = trip.tripId);
    final result = await LogisticsService.instance.optimizeTrip(trip.tripId);
    if (!mounted) return;
    setState(() => _busyTripId = null);
    if (result.authExpired) AuthService.sessionExpired.value = true;
    final data = result.data;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: TrText(data == null
            ? result.message
            : (data.optimized ? 'Stop order suggested. Check it before you leave.' : (data.detail ?? 'Your stop order was kept.'))),
      ));
    await _data.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _data,
      builder: (context, _) {
        final active = _data.trips.where((t) => t.isActive).toList();
        final done = _data.trips.where((t) => !t.isActive).toList();
        final openId = _choseTrip ? _openTrip : active.firstOrNull?.tripId;
        return Scaffold(
          backgroundColor: AppColors.page,
          appBar: logisticsAppBar(
            title: 'Trips',
            subtitle: 'Start trips and mark them delivered',
            actions: [
              LogisticsHeaderButton(
                icon: Icons.refresh_rounded,
                tooltip: 'Refresh',
                onPressed: _data.loading ? null : _data.refresh,
              ),
            ],
          ),
          body: RefreshIndicator(
            color: LogisticsColors.dark,
            onRefresh: _data.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                if (_data.error != null) _ErrorBanner(message: _data.error!, onRetry: _data.refresh),
                if (_data.hasLoaded && _data.trips.isEmpty)
                  const EmptyState(
                    icon: Icons.route_outlined,
                    title: 'No trips yet',
                    message: 'Go to Deliveries, tick the orders to carry, and plan a trip on one of your vehicles.',
                  ),
                if (active.isNotEmpty) ...[
                  const _SectionTitle('Active'),
                  for (final t in active)
                    // A v3 trip follows its deliveries: no Start / Complete.
                    _dropTrip(t, openId, (open) => _TripCard(
                      trip: t,
                      open: open,
                      busy: _busyTripId == t.tripId,
                      onAdvance: t.isV3 ? null : () => _advance(t),
                      onSuggest: t.isV3 && t.status == TripStatus.planned ? () => _suggestStops(t) : null,
                    )),
                ],
                if (done.isNotEmpty) ...[
                  const _SectionTitle('Completed'),
                  for (final t in done.take(20))
                    _dropTrip(t, openId, (open) => _TripCard(trip: t, open: open, busy: false, onAdvance: null)),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TripCard extends StatelessWidget {
  final LogisticsTrip trip;
  final bool busy;
  final VoidCallback? onAdvance;

  /// Planned v3 Trip: ask the server for a Suggested Stop Order.
  final VoidCallback? onSuggest;

  /// Closed, only the trip, status, vehicle and number of orders show.
  final bool open;

  const _TripCard({required this.trip, required this.open, required this.busy, required this.onAdvance, this.onSuggest});

  @override
  Widget build(BuildContext context) {
    final data = LogisticsController.instance;
    final vehicle = data.vehicleById(trip.vehicleId);
    final (color, bg) = switch (trip.status) {
      TripStatus.planned => (const Color(0xFFA33B00), const Color(0xFFFFF3E0)),
      TripStatus.inTransit || TripStatus.completed => (LogisticsColors.dark, LogisticsColors.light),
      _ => (AppColors.textMuted, AppColors.line),
    };
    double kg = 0;
    for (final id in trip.orderIds) {
      kg += data.deliveryById(id)?.quantityKg ?? 0;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.cardBox(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OrderNumberBadge(label: 'Trip #${trip.tripId}', color: LogisticsColors.dark),
                ),
              ),
              OrderStatusTag(label: TripStatus.label(trip.status), color: color, background: bg),
              DropArrow(open: open, color: LogisticsColors.dark),
            ],
          ),
          IconLine(
            icon: Icons.local_shipping_outlined,
            text: vehicle == null ? 'Vehicle #${trip.vehicleId ?? '—'}' : '${vehicle.model} • ${vehicle.plateNumber}',
          ),
          if (!open)
            IconLine(
              icon: Icons.inventory_2_outlined,
              text: trip.orderIds.length == 1 ? '1 order' : '${trip.orderIds.length} orders',
            ),
          if (open) ...[
          if (trip.driverName != null) IconLine(icon: Icons.badge_outlined, text: 'Driver: ${trip.driverName}'),
          IconLine(icon: Icons.schedule, text: 'ETA: ${formatDateTime(trip.eta)}', muted: trip.eta == null),
          IconLine(
            icon: Icons.scale_outlined,
            text: '${formatKg(kg > 0 ? kg : null)}'
                '${trip.weightUtilizationPct != null ? ' • ${trip.weightUtilizationPct!.toStringAsFixed(0)}% of the truck' : ''}',
          ),
          if (trip.stopOrderSource != null)
            IconLine(
              icon: Icons.alt_route_rounded,
              text: trip.stopOrderSource == 'suggested'
                  ? [
                      'Stop order suggested by FTH',
                      if (trip.routeKm != null) '${trip.routeKm!.toStringAsFixed(0)} km',
                      if (trip.routeMinutes != null) 'about ${trip.routeMinutes! ~/ 60} h ${trip.routeMinutes! % 60} min driving (estimate)',
                    ].join(' • ')
                  : 'Your own stop order',
            ),
          if (trip.isV3 && trip.pickupOrderIds.isNotEmpty)
            IconLine(
              icon: Icons.agriculture_outlined,
              text: 'Pickups: ${trip.pickupOrderIds.map((id) => '#$id').join(' → ')}',
            ),
          if (onSuggest != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: busy ? null : onSuggest,
                icon: const Icon(Icons.auto_fix_high_rounded, color: LogisticsColors.dark),
                label: const TrText('Suggest stop order', style: TextStyle(color: LogisticsColors.dark, fontWeight: FontWeight.bold)),
                style: TextButton.styleFrom(minimumSize: const Size(48, 44)),
              ),
            ),
          const SizedBox(height: 8),
          for (var i = 0; i < trip.orderIds.length; i++)
            Builder(builder: (context) {
              final d = data.deliveryById(trip.orderIds[i]);
              return Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 11,
                      backgroundColor: AppColors.pale(LogisticsColors.light),
                      child: TrText('${i + 1}',
                          style: const TextStyle(fontSize: 11, color: LogisticsColors.dark, fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TrText(
                        'Order #${trip.orderIds[i]}${d == null ? '' : ' • ${formatKg(d.quantityKg)} → ${d.destination?.oneLine ?? 'no drop-off address'}'}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              );
            }),
          if (trip.isActive) ...[
            const SizedBox(height: 12),
            Builder(builder: (context) {
              final deliveries = [
                for (final id in trip.orderIds) ?data.deliveryById(id),
              ];
              return SizedBox(
                width: double.infinity,
                child: _NavigateButton(
                  label: 'Navigate trip: farms, then buyers',
                  icon: Icons.navigation_rounded,
                  stops: LogisticsNavigation.tripStops(deliveries),
                  wide: true,
                ),
              );
            }),
          ],
          if (trip.isV3 && trip.isActive)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: MoreInfo(
                summary: 'This trip updates by itself',
                color: LogisticsColors.dark,
                details: [
                  'This trip moves by itself: In transit after the first pickup, Completed when every delivery has arrived. '
                      'Mark each delivery in the Deliveries tab.',
                ],
              ),
            ),
          if (onAdvance != null) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: busy ? null : onAdvance,
                icon: busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Icon(trip.status == TripStatus.planned ? Icons.play_arrow_rounded : Icons.task_alt),
                label: TrText(
                  trip.status == TripStatus.planned ? 'Start trip' : 'Mark as delivered',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: LogisticsColors.dark,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          ],
          ],
        ],
      ),
    );
  }
}

/// Opens Google Maps with directions through [stops]. Greyed out when there
/// is no address to go to.
class _NavigateButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final List<String> stops;

  /// Full-width outlined button (trips) instead of a small text button.
  final bool wide;

  const _NavigateButton({required this.label, required this.icon, required this.stops, this.wide = false});

  @override
  Widget build(BuildContext context) {
    final onPressed = stops.isEmpty ? null : () => LogisticsNavigation.open(context, stops);
    if (wide) {
      return OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon),
        label: TrText(label, style: const TextStyle(fontWeight: FontWeight.bold)),
        style: OutlinedButton.styleFrom(
          foregroundColor: LogisticsColors.dark,
          side: const BorderSide(color: LogisticsColors.primary),
          minimumSize: const Size(48, 46),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      );
    }
    return TextButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.navigation_outlined, size: 18),
      label: TrText(label),
      style: TextButton.styleFrom(foregroundColor: LogisticsColors.primary),
    );
  }
}
