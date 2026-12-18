import 'package:flutter/material.dart';
import '../../services/auth_service.dart';
import '../../services/logistics_service.dart';
import 'logistics_common.dart';
import '../../localization/app_phrases.dart';
import 'logistics_navigation.dart';

// Deliveries tab: orders whose buyers chose this company. Orders waiting for
// a trip can be ticked and put on one vehicle as a planned trip.
//
// Trips tab: planned trips are started (in transit), and trips on the road
// are completed, which marks every order on them delivered for the buyers.

class LogisticsDeliveriesTab extends StatefulWidget {
  /// Opens the Vehicles tab (when there is no vehicle to plan a trip with).
  final VoidCallback onOpenVehicles;

  /// Opens the Trips tab after a trip was created.
  final VoidCallback onOpenTrips;

  const LogisticsDeliveriesTab({super.key, required this.onOpenVehicles, required this.onOpenTrips});

  @override
  State<LogisticsDeliveriesTab> createState() => _LogisticsDeliveriesTabState();
}

class _LogisticsDeliveriesTabState extends State<LogisticsDeliveriesTab> {
  final LogisticsController _data = LogisticsController.instance;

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
    setState(() {
      if (!_selected.remove(d.orderId)) _selected.add(d.orderId);
    });
  }

  Future<void> _createTrip() async {
    final trip = await showModalBottomSheet<LogisticsTrip>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _CreateTripSheet(orderIds: List.of(_selected), totalKg: _selectedKg(), onOpenVehicles: widget.onOpenVehicles),
    );
    if (trip == null || !mounted) return;
    setState(_selected.clear);
    await _data.refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: TrText('Trip #${trip.tripId} planned with ${trip.orderIds.length} '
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

        return Scaffold(
          backgroundColor: LogisticsColors.background,
          appBar: logisticsAppBar(
            title: 'Deliveries',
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
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
              children: [
                if (!_data.hasLoaded && _data.loading)
                  const Padding(
                    padding: EdgeInsets.only(top: 80),
                    child: Center(child: CircularProgressIndicator(color: LogisticsColors.dark)),
                  )
                else ...[
                  if (_data.error != null) _ErrorBanner(message: _data.error!, onRetry: _data.refresh),
                  _CountsRow(waiting: waiting.length, onTrip: onTrip.length, delivered: delivered.length),
                  const SizedBox(height: 16),
                  if (_data.deliveries.isEmpty)
                    const EmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: 'No deliveries yet',
                      message: 'When a buyer chooses your company for an order, it shows up here. '
                          'Pull down to check again.',
                    ),
                  if (waiting.isNotEmpty) ...[
                    const _SectionTitle('Waiting for a trip', hint: 'Tick the orders to put on one vehicle.'),
                    for (final d in waiting)
                      _DeliveryCard(
                        delivery: d,
                        selected: _selected.contains(d.orderId),
                        stopNumber: _selected.contains(d.orderId) ? _selected.indexOf(d.orderId) + 1 : null,
                        onToggle: () => _toggle(d),
                      ),
                  ],
                  if (onTrip.isNotEmpty) ...[
                    const _SectionTitle('On a trip'),
                    for (final d in onTrip) _DeliveryCard(delivery: d),
                  ],
                  if (delivered.isNotEmpty) ...[
                    const _SectionTitle('Delivered'),
                    for (final d in delivered.reversed.take(20)) _DeliveryCard(delivery: d),
                  ],
                ],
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

class _CountsRow extends StatelessWidget {
  final int waiting;
  final int onTrip;
  final int delivered;

  const _CountsRow({required this.waiting, required this.onTrip, required this.delivered});

  @override
  Widget build(BuildContext context) {
    Widget tile(String value, String label, IconData icon) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 18, color: LogisticsColors.dark),
                const SizedBox(height: 6),
                TrText(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                TrText(label, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
              ],
            ),
          ),
        );
    return Row(
      children: [
        tile('$waiting', 'Waiting', Icons.hourglass_empty_rounded),
        const SizedBox(width: 10),
        tile('$onTrip', 'On a trip', Icons.local_shipping_outlined),
        const SizedBox(width: 10),
        tile('$delivered', 'Delivered', Icons.check_circle_outline),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  final String? hint;

  const _SectionTitle(this.text, {this.hint});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TrText(
            context.tr(text).toUpperCase(),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey.shade600, letterSpacing: 1),
          ),
          if (hint != null) TrText(hint!, style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
        ],
      ),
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
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.shade100),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: Colors.red.shade700, size: 20),
          const SizedBox(width: 8),
          Expanded(child: TrText(message, style: TextStyle(color: Colors.red.shade800, fontSize: 13))),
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

  const _DeliveryCard({required this.delivery, this.selected = false, this.stopNumber, this.onToggle});

  @override
  Widget build(BuildContext context) {
    final d = delivery;
    final (chip, chipColor, chipBg) = d.isDelivered
        ? ('Delivered', const Color(0xFF2E7D32), const Color(0xFFE8F5E9))
        : d.tripId != null
            ? ('Trip #${d.tripId}', LogisticsColors.dark, LogisticsColors.light)
            : ('Waiting', const Color(0xFFE65100), const Color(0xFFFFF3E0));

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: selected ? LogisticsColors.primary : Colors.grey.shade200, width: selected ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (onToggle != null) ...[
                    SizedBox(
                      width: 28,
                      height: 28,
                      child: selected
                          ? CircleAvatar(
                              backgroundColor: LogisticsColors.dark,
                              child: TrText('$stopNumber',
                                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                            )
                          : Icon(Icons.radio_button_unchecked, color: Colors.grey.shade400),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: TrText(
                      'Order #${d.orderId} • ${formatKg(d.quantityKg)}',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                  StatusChip(label: chip, color: chipColor, background: chipBg),
                ],
              ),
              const SizedBox(height: 4),
              IconLine(icon: Icons.event_outlined, text: 'Deliver by ${formatDay(d.deliveryDate)}', muted: d.deliveryDate == null),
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
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () => openLogisticsChat(context, d.farmerId, who: 'farmer'),
                    icon: const Icon(Icons.chat_bubble_outline, size: 18),
                    label: const TrText('Farmer'),
                    style: TextButton.styleFrom(foregroundColor: LogisticsColors.dark),
                  ),
                  TextButton.icon(
                    onPressed: () => openLogisticsChat(context, d.buyerId, who: 'buyer'),
                    icon: const Icon(Icons.chat_bubble_outline, size: 18),
                    label: const TrText('Buyer'),
                    style: TextButton.styleFrom(foregroundColor: LogisticsColors.dark),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --- Create trip ------------------------------------------------------------

class _CreateTripSheet extends StatefulWidget {
  final List<int> orderIds;
  final double totalKg;
  final VoidCallback onOpenVehicles;

  const _CreateTripSheet({required this.orderIds, required this.totalKg, required this.onOpenVehicles});

  @override
  State<_CreateTripSheet> createState() => _CreateTripSheetState();
}

class _CreateTripSheetState extends State<_CreateTripSheet> {
  final LogisticsController _data = LogisticsController.instance;
  int? _vehicleId;
  DateTime? _eta;
  bool _saving = false;
  String? _error;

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
    if (vehicleId == null) {
      setState(() => _error = 'Choose a vehicle.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await LogisticsService.instance.createTrip(vehicleId: vehicleId, orderIds: widget.orderIds, eta: _eta);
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
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
              ),
              const SizedBox(height: 16),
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
                        color: picked ? LogisticsColors.light : Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: picked ? LogisticsColors.primary : Colors.grey.shade300),
                        ),
                        child: ListTile(
                          enabled: problem == null && !_saving,
                          onTap: () => setState(() {
                            _vehicleId = v.id;
                            _error = null;
                          }),
                          leading: Icon(
                            picked ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                            color: problem != null ? Colors.grey.shade300 : LogisticsColors.dark,
                          ),
                          title: TrText('${v.model} • ${v.plateNumber}'),
                          subtitle: TrText(
                            problem ??
                                'Up to ${formatKg(v.maxWeightKg)}'
                                    '${v.maxWeightKg != null && v.maxWeightKg! > 0 ? ' • ${(widget.totalKg / v.maxWeightKg! * 100).toStringAsFixed(0)}% full' : ''}'
                                    '${v.refrigerated ? ' • Refrigerated' : ''}',
                            style: TextStyle(color: problem != null ? Colors.red.shade400 : Colors.grey.shade700),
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
                TrText(_error!, style: TextStyle(color: Colors.red.shade700, fontSize: 13)),
              ],
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _saving || vehicles.isEmpty ? null : _create,
                style: ElevatedButton.styleFrom(
                  backgroundColor: LogisticsColors.dark,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _data,
      builder: (context, _) {
        final active = _data.trips.where((t) => t.isActive).toList();
        final done = _data.trips.where((t) => !t.isActive).toList();
        return Scaffold(
          backgroundColor: LogisticsColors.background,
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
                  for (final t in active) _TripCard(trip: t, busy: _busyTripId == t.tripId, onAdvance: () => _advance(t)),
                ],
                if (done.isNotEmpty) ...[
                  const _SectionTitle('Completed'),
                  for (final t in done.take(20)) _TripCard(trip: t, busy: false, onAdvance: null),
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

  const _TripCard({required this.trip, required this.busy, required this.onAdvance});

  @override
  Widget build(BuildContext context) {
    final data = LogisticsController.instance;
    final vehicle = data.vehicleById(trip.vehicleId);
    final (color, bg) = switch (trip.status) {
      TripStatus.planned => (const Color(0xFFE65100), const Color(0xFFFFF3E0)),
      TripStatus.inTransit => (LogisticsColors.dark, LogisticsColors.light),
      TripStatus.completed => (const Color(0xFF2E7D32), const Color(0xFFE8F5E9)),
      _ => (Colors.grey.shade700, Colors.grey.shade200),
    };
    double kg = 0;
    for (final id in trip.orderIds) {
      kg += data.deliveryById(id)?.quantityKg ?? 0;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border(left: BorderSide(color: color, width: 4)),
        boxShadow: [BoxShadow(color: Colors.grey.withValues(alpha: 0.08), blurRadius: 6)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TrText('Trip #${trip.tripId}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              StatusChip(label: TripStatus.label(trip.status), color: color, background: bg),
            ],
          ),
          IconLine(
            icon: Icons.local_shipping_outlined,
            text: vehicle == null ? 'Vehicle #${trip.vehicleId ?? '—'}' : '${vehicle.model} • ${vehicle.plateNumber}',
          ),
          IconLine(icon: Icons.schedule, text: 'ETA: ${formatDateTime(trip.eta)}', muted: trip.eta == null),
          IconLine(
            icon: Icons.scale_outlined,
            text: '${formatKg(kg > 0 ? kg : null)}'
                '${trip.weightUtilizationPct != null ? ' • ${trip.weightUtilizationPct!.toStringAsFixed(0)}% of the truck' : ''}',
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
                      backgroundColor: LogisticsColors.light,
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
                  backgroundColor: trip.status == TripStatus.planned ? LogisticsColors.dark : const Color(0xFF2E7D32),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
