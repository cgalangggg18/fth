import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:farmm/theme/app_theme.dart';
import '../../localization/app_phrases.dart';
import '../../services/highway_entrances.dart';
import '../../services/logistics_service.dart';
import '../../services/route_planner.dart';
import 'logistics_common.dart';
import 'logistics_navigation.dart';

const Color _farmColor = Color(0xFF2E7D32);
const Color _buyerColor = Color(0xFFF57C00);
const Color _highwayColor = Color(0xFF546E7A);

/// The planner's view of one of this company's deliveries.
PlanDelivery planDeliveryOf(LogisticsDelivery d) => PlanDelivery(
      orderId: d.orderId,
      farm: GeoPoint.tryParse(d.pickup?.gps),
      buyer: GeoPoint.tryParse(d.destination?.gps),
      kg: d.quantityKg ?? 0,
      date: d.deliveryDate,
      farmLabel: [?d.cropName, ?d.pickup?.shortPlace].where((s) => s.isNotEmpty).join(' • '),
      buyerLabel: d.destination?.shortPlace ?? '',
    );

/// What the route plan hands to the trip sheet.
class RoutePlanResult {
  /// Drop-off order for the server.
  final List<int> orderIds;

  /// Estimated arrival at the last buyer.
  final DateTime? eta;

  /// Pickup order (farms), saved on a v3 Trip as the company's own stop
  /// order (capstone ticket 31).
  final List<int> pickupOrderIds;

  const RoutePlanResult({required this.orderIds, this.eta, this.pickupOrderIds = const []});
}

/// Route optimization for the ticked deliveries: farms first, ending near
/// the highway entrance (when one is set), then the buyers, each part in the
/// shortest order found. The manager can drag stops to change the order;
/// distance and time are worked out again each time.
class RoutePlanScreen extends StatefulWidget {
  final List<LogisticsDelivery> deliveries;

  const RoutePlanScreen({super.key, required this.deliveries});

  @override
  State<RoutePlanScreen> createState() => _RoutePlanScreenState();
}

class _RoutePlanScreenState extends State<RoutePlanScreen> {
  late final List<PlanDelivery> _plan = [for (final d in widget.deliveries) planDeliveryOf(d)];
  late PlannedRoute _route = planRoute(_plan, entrances: highwayEntrances);
  late DateTime _departure = _defaultDeparture();
  bool _changed = false;

  /// 6:00 AM on the first pickup date, or soon from now when that is past.
  DateTime _defaultDeparture() {
    final now = DateTime.now();
    final dates = [for (final d in _plan) ?d.date]..sort();
    if (dates.isNotEmpty) {
      final day = dates.first;
      final six = DateTime(day.year, day.month, day.day, 6);
      if (six.isAfter(now)) return six;
    }
    final soon = now.add(const Duration(minutes: 30));
    return DateTime(soon.year, soon.month, soon.day, soon.hour, soon.minute - soon.minute % 15);
  }

  void _bestOrder() => setState(() {
        _route = planRoute(_plan, entrances: highwayEntrances);
        _changed = false;
      });

  /// Moves a stop within its own part (farms among farms, buyers among buyers).
  void _move(StopKind kind, int oldIndex, int newIndex) {
    final part = kind == StopKind.farm ? _route.farms : _route.buyers;
    if (newIndex > oldIndex) newIndex -= 1;
    final moved = List.of(part);
    moved.insert(newIndex, moved.removeAt(oldIndex));
    final highway = [for (final s in _route.stops) if (s.kind == StopKind.highway) s];
    final stops = kind == StopKind.farm ? [...moved, ...highway, ..._route.buyers] : [..._route.farms, ...highway, ...moved];
    setState(() {
      _route = measureRoute(stops, _route.withoutPins, _route.highway);
      _changed = true;
    });
  }

  Future<void> _pickDeparture() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _departure.isBefore(now) ? now : _departure,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 60)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_departure));
    if (time == null || !mounted) return;
    setState(() => _departure = DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  String _duration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes % 60;
    if (h == 0) return context.trf('{m} min', {'m': m});
    return context.trf('{h} h {m} min', {'h': h, 'm': m});
  }

  void _done() {
    final hasRoute = _route.stops.isNotEmpty;
    Navigator.pop(
      context,
      RoutePlanResult(
        orderIds: _route.dropOffOrder,
        eta: hasRoute ? _route.arrival(_departure) : null,
        pickupOrderIds: [for (final s in _route.farms) ...s.orderIds],
      ),
    );
  }

  /// Road km and minutes along [_route] from the server's road router
  /// (OpenStreetMap; capstone ticket 32), or null while unknown. The
  /// straight-line estimate stays when the router can't answer.
  ({double km, int minutes})? _road;
  PlannedRoute? _roadFor;

  Future<void> _loadRoad(PlannedRoute route) async {
    _roadFor = route;
    final points = [for (final s in route.stops) (lat: s.point.lat, lng: s.point.lng)];
    if (points.length < 2 || points.length > 25) return;
    final r = await LogisticsService.instance.roadMatrix(points);
    if (!mounted || !identical(_roadFor, route)) return;
    final m = r.data;
    if (m == null) return;
    double km = 0;
    int minutes = 0;
    for (var i = 0; i + 1 < points.length; i++) {
      final k = m.km.length > i && m.km[i].length > i + 1 ? m.km[i][i + 1] : null;
      final t = m.minutes.length > i && m.minutes[i].length > i + 1 ? m.minutes[i][i + 1] : null;
      if (k == null || t == null) return;
      km += k;
      minutes += t;
    }
    setState(() => _road = (km: km, minutes: minutes));
  }

  @override
  Widget build(BuildContext context) {
    final route = _route;
    if (!identical(_roadFor, route)) {
      _road = null;
      _loadRoad(route);
    }
    final noPins = route.stops.isEmpty;
    final time = DateFormat('MMM d, h:mm a');
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
        elevation: 0,
        title: const TrText('Route plan', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          if (_changed)
            TextButton.icon(
              onPressed: _bestOrder,
              icon: const Icon(Icons.auto_fix_high_rounded, color: LogisticsColors.dark),
              label: const TrText('Best order', style: TextStyle(color: LogisticsColors.dark, fontWeight: FontWeight.bold)),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (noPins)
            _Notice(
              icon: Icons.wrong_location_outlined,
              text: 'These deliveries have no map pins, so no route can be worked out. They go in the order you ticked them.',
            )
          else ...[
            // Summary: distance, time, arrival.
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: LogisticsColors.light,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: LogisticsColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 18,
                    runSpacing: 6,
                    children: [
                      _Figure(icon: Icons.route_rounded, text: context.trf('About {km} km', {'km': route.totalKm.toStringAsFixed(0)})),
                      _Figure(icon: Icons.schedule_rounded, text: context.trf('About {time}', {'time': _duration(route.duration)})),
                      _Figure(
                        icon: Icons.flag_rounded,
                        text: context.trf('Arrives about {time}', {'time': time.format(route.arrival(_departure))}),
                      ),
                    ],
                  ),
                  if (_road != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      context.trf('By road: {km} km, about {time} of driving (estimate) · © OpenStreetMap contributors', {
                        'km': _road!.km.toStringAsFixed(0),
                        'time': _duration(Duration(minutes: _road!.minutes)),
                      }),
                      style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                    ),
                  ],
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: _pickDeparture,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          const Icon(Icons.edit_calendar_outlined, size: 20, color: LogisticsColors.dark),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TrText(
                              'Leaves the first farm: {time}',
                              values: {'time': time.format(_departure)},
                              style: const TextStyle(color: LogisticsColors.dark, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _RouteSketch(stops: route.stops),
            const SizedBox(height: 4),
            Wrap(
              spacing: 14,
              children: const [
                _Legend(color: _farmColor, label: 'Farm pickup'),
                _Legend(color: _highwayColor, label: 'Highway entrance'),
                _Legend(color: _buyerColor, label: 'Buyer drop-off'),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => LogisticsNavigation.open(context, [for (final s in route.stops) s.point.query]),
              icon: const Icon(Icons.map_outlined),
              label: const TrText('Open in Google Maps'),
              style: OutlinedButton.styleFrom(
                foregroundColor: LogisticsColors.dark,
                minimumSize: const Size.fromHeight(48),
                side: const BorderSide(color: LogisticsColors.dark),
              ),
            ),
            _StopSection(
              title: 'Farm pickups',
              hint: 'Hold and drag a stop to change the order.',
              color: _farmColor,
              stops: route.farms,
              numberFrom: 1,
              onMove: (a, b) => _move(StopKind.farm, a, b),
            ),
            if (route.highway != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: _StopTile(
                  number: null,
                  color: _highwayColor,
                  icon: Icons.add_road_rounded,
                  title: route.highway!.highway,
                  subtitle: context.trf('Enter at {name}', {'name': route.highway!.name}),
                ),
              ),
            _StopSection(
              title: 'Buyer drop-offs',
              hint: 'This is the drop-off order saved with the trip.',
              color: _buyerColor,
              stops: route.buyers,
              numberFrom: route.farms.length + 1,
              onMove: (a, b) => _move(StopKind.buyer, a, b),
            ),
          ],
          if (route.withoutPins.isNotEmpty && !noPins) ...[
            const SizedBox(height: 12),
            _Notice(
              icon: Icons.wrong_location_outlined,
              text: 'No map pin, so these go last: {orders}',
              values: {'orders': route.withoutPins.map((id) => '#$id').join(', ')},
            ),
          ],
          const SizedBox(height: 16),
          TrText(
            'Distances and times are estimates from the map pins (straight line × 1.3 for roads, 35 km/h on local roads, 70 km/h on the expressway, 15 minutes at each stop). Traffic and road conditions change them.',
            style: TextStyle(fontSize: 12.5, color: AppColors.textMuted, height: 1.35),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: ElevatedButton.icon(
            onPressed: _done,
            icon: const Icon(Icons.arrow_forward_rounded),
            label: const TrText('Next: driver and vehicle', style: TextStyle(fontWeight: FontWeight.bold)),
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
  }
}

class _Figure extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Figure({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: LogisticsColors.dark),
          const SizedBox(width: 6),
          Text(text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.text)),
        ],
      );
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  const _Legend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          TrText(label, style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
        ],
      );
}

class _Notice extends StatelessWidget {
  final IconData icon;
  final String text;
  final Map<String, Object?>? values;
  const _Notice({required this.icon, required this.text, this.values});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFFFFF8E1), borderRadius: BorderRadius.circular(12)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: const Color(0xFFE65100)),
            const SizedBox(width: 10),
            Expanded(child: TrText(text, values: values, style: TextStyle(color: AppColors.text, height: 1.35))),
          ],
        ),
      );
}

/// A part of the route (farms or buyers) whose stops can be dragged.
class _StopSection extends StatelessWidget {
  final String title;
  final String hint;
  final Color color;
  final List<RouteStop> stops;
  final int numberFrom;
  final void Function(int oldIndex, int newIndex) onMove;

  const _StopSection({
    required this.title,
    required this.hint,
    required this.color,
    required this.stops,
    required this.numberFrom,
    required this.onMove,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        TrText(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color)),
        TrText(hint, style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
        const SizedBox(height: 8),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: stops.length,
          onReorder: onMove,
          itemBuilder: (context, i) {
            final s = stops[i];
            final orders = s.orderIds.map((id) => '#$id').join(', ');
            return Padding(
              key: ValueKey('${s.kind.name}-${s.point.query}'),
              padding: const EdgeInsets.only(bottom: 8),
              child: ReorderableDelayedDragStartListener(
                index: i,
                child: _StopTile(
                  number: numberFrom + i,
                  color: color,
                  title: s.label.isEmpty ? context.trf('Order {orders}', {'orders': orders}) : s.label,
                  subtitle: context.trf('Order {orders}', {'orders': orders}),
                  trailing: stops.length > 1
                      ? ReorderableDragStartListener(
                          index: i,
                          child: const Padding(
                            padding: EdgeInsets.all(12),
                            child: Icon(Icons.drag_indicator_rounded),
                          ),
                        )
                      : null,
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _StopTile extends StatelessWidget {
  final int? number;
  final Color color;
  final IconData? icon;
  final String title;
  final String subtitle;
  final Widget? trailing;

  const _StopTile({required this.number, required this.color, required this.title, required this.subtitle, this.icon, this.trailing});

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: color,
                child: number != null
                    ? Text('$number', textScaler: TextScaler.noScaling, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))
                    : Icon(icon, color: Colors.white, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.text)),
                    Text(subtitle, style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      );
}

/// A simple drawing of the route from the map pins (no map tiles, so it
/// works without signal): numbered stops joined in order.
class _RouteSketch extends StatelessWidget {
  final List<RouteStop> stops;
  const _RouteSketch({required this.stops});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.tr('Drawing of the route'),
      child: Container(
        height: 220,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: CustomPaint(painter: _SketchPainter(stops), size: Size.infinite),
      ),
    );
  }
}

class _SketchPainter extends CustomPainter {
  final List<RouteStop> stops;
  _SketchPainter(this.stops);

  @override
  void paint(Canvas canvas, Size size) {
    if (stops.isEmpty) return;
    // Equirectangular projection, longitude scaled by cos(latitude).
    final midLat = stops.map((s) => s.point.lat).reduce((a, b) => a + b) / stops.length;
    final k = math.cos(midLat * math.pi / 180);
    final xs = stops.map((s) => s.point.lng * k).toList();
    final ys = stops.map((s) => -s.point.lat).toList();
    final minX = xs.reduce(math.min), maxX = xs.reduce(math.max);
    final minY = ys.reduce(math.min), maxY = ys.reduce(math.max);
    const pad = 26.0;
    final w = size.width - pad * 2, h = size.height - pad * 2;
    final spanX = maxX - minX, spanY = maxY - minY;
    final scale = (spanX == 0 && spanY == 0) ? 1.0 : math.min(spanX == 0 ? double.infinity : w / spanX, spanY == 0 ? double.infinity : h / spanY);
    Offset at(int i) => Offset(
          pad + (spanX == 0 ? w / 2 : (xs[i] - minX) * scale + (w - spanX * scale) / 2),
          pad + (spanY == 0 ? h / 2 : (ys[i] - minY) * scale + (h - spanY * scale) / 2),
        );

    final line = Paint()
      ..color = LogisticsColors.dark.withValues(alpha: 0.55)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (int i = 1; i < stops.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(path, line);

    int number = 0;
    for (int i = 0; i < stops.length; i++) {
      final s = stops[i];
      final color = switch (s.kind) {
        StopKind.farm => _farmColor,
        StopKind.buyer => _buyerColor,
        StopKind.highway => _highwayColor,
      };
      final c = at(i);
      canvas.drawCircle(c, 13, Paint()..color = Colors.white);
      canvas.drawCircle(c, 11, Paint()..color = color);
      final label = s.kind == StopKind.highway ? 'H' : '${++number}';
      final tp = TextPainter(
        text: TextSpan(text: label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_SketchPainter old) => old.stops != stops;
}
