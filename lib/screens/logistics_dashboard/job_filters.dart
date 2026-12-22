import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../localization/app_phrases.dart';
import '../../services/auth_service.dart';
import '../../services/logistics_service.dart';
import 'logistics_common.dart';

/// How open deliveries are sorted.
enum JobSort {
  soonest('Pickup date: soonest'),
  shortest('Distance: shortest'),
  heaviest('Weight: heaviest'),
  highestFee('Delivery fee: highest');

  final String label;
  const JobSort(this.label);
}

/// Job selection preferences of a logistics company (paper, Objective 5:
/// "job selection filtered by distance from the buyer and the farmer, date,
/// weight, and lead time"). Saved on the phone, per account.
class JobFilters {
  final JobSort sort;

  /// Farm-to-buyer road distance, at most.
  final double? maxKm;

  /// Pickup within this many days from today (0 = today).
  final int? withinDays;

  /// Weight at most this; [fitsTruck] = at most the biggest truck.
  final double? maxKg;
  final bool fitsTruck;

  /// Lead time: at least this many days until the pickup date.
  final int? minLeadDays;

  /// Straight-line km from the company's registered address to the pickup
  /// area / the drop-off area (worked out by the server, capstone ticket 09;
  /// needs the company address's map pin).
  final double? maxKmToPickup;
  final double? maxKmFromDropoff;

  /// Pickup Date on or after / on or before.
  final DateTime? pickupFrom;
  final DateTime? pickupTo;

  const JobFilters({
    this.sort = JobSort.soonest,
    this.maxKm,
    this.withinDays,
    this.maxKg,
    this.fitsTruck = false,
    this.minLeadDays,
    this.maxKmToPickup,
    this.maxKmFromDropoff,
    this.pickupFrom,
    this.pickupTo,
  });

  /// How many filters are on (sorting doesn't count).
  int get activeCount =>
      [maxKm, withinDays, maxKg, minLeadDays, maxKmToPickup, maxKmFromDropoff].where((v) => v != null).length +
      (fitsTruck ? 1 : 0) +
      (pickupFrom != null || pickupTo != null ? 1 : 0);

  /// The filters only the server can apply (straight-line km from the
  /// company address), as query parameters for `GET open-deliveries/`.
  String get serverQuery => [
        if (maxKmToPickup != null) 'max_km_to_pickup=${maxKmToPickup!.toStringAsFixed(2)}',
        if (maxKmFromDropoff != null) 'max_km_from_dropoff=${maxKmFromDropoff!.toStringAsFixed(2)}',
      ].join('&');

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  JobFilters copyWith({
    JobSort? sort,
    double? Function()? maxKm,
    int? Function()? withinDays,
    double? Function()? maxKg,
    bool? fitsTruck,
    int? Function()? minLeadDays,
    double? Function()? maxKmToPickup,
    double? Function()? maxKmFromDropoff,
    DateTime? Function()? pickupFrom,
    DateTime? Function()? pickupTo,
  }) =>
      JobFilters(
        sort: sort ?? this.sort,
        maxKm: maxKm == null ? this.maxKm : maxKm(),
        withinDays: withinDays == null ? this.withinDays : withinDays(),
        maxKg: maxKg == null ? this.maxKg : maxKg(),
        fitsTruck: fitsTruck ?? this.fitsTruck,
        minLeadDays: minLeadDays == null ? this.minLeadDays : minLeadDays(),
        maxKmToPickup: maxKmToPickup == null ? this.maxKmToPickup : maxKmToPickup(),
        maxKmFromDropoff: maxKmFromDropoff == null ? this.maxKmFromDropoff : maxKmFromDropoff(),
        pickupFrom: pickupFrom == null ? this.pickupFrom : pickupFrom(),
        pickupTo: pickupTo == null ? this.pickupTo : pickupTo(),
      );

  /// Whole days from [today] to [date] (negative when past).
  static int? leadDays(DateTime? date, DateTime today) {
    if (date == null) return null;
    final d = DateTime(date.year, date.month, date.day);
    final t = DateTime(today.year, today.month, today.day);
    return d.difference(t).inDays;
  }

  /// [biggestTruckKg]: the company's biggest truck, for "Fits my trucks".
  bool shows(OpenDelivery o, {required DateTime today, double? biggestTruckKg}) {
    final km = o.distanceKm;
    if (maxKm != null && (km == null || km > maxKm!)) return false;
    final lead = leadDays(o.pickupDate, today);
    if (withinDays != null && (lead == null || lead > withinDays!)) return false;
    if (minLeadDays != null && (lead == null || lead < minLeadDays!)) return false;
    final kg = o.weightKg;
    if (maxKg != null && (kg == null || kg > maxKg!)) return false;
    if (fitsTruck && biggestTruckKg != null && (kg == null || kg > biggestTruckKg)) return false;
    final day = o.pickupDate == null ? null : DateTime(o.pickupDate!.year, o.pickupDate!.month, o.pickupDate!.day);
    if (pickupFrom != null && (day == null || day.isBefore(pickupFrom!))) return false;
    if (pickupTo != null && (day == null || day.isAfter(pickupTo!))) return false;
    return true;
  }

  /// Sorted copy of [jobs]. Jobs missing the sorted value go last.
  List<OpenDelivery> sorted(Iterable<OpenDelivery> jobs) {
    int nullsLast(Comparable<dynamic>? a, Comparable<dynamic>? b, {bool descending = false}) {
      if (a == null && b == null) return 0;
      if (a == null) return 1;
      if (b == null) return -1;
      return descending ? b.compareTo(a) : a.compareTo(b);
    }

    final list = jobs.toList();
    list.sort((a, b) {
      final c = switch (sort) {
        JobSort.soonest => nullsLast(a.pickupDate, b.pickupDate),
        JobSort.shortest => nullsLast(a.distanceKm, b.distanceKm),
        JobSort.heaviest => nullsLast(a.weightKg, b.weightKg, descending: true),
        JobSort.highestFee => nullsLast(a.deliveryFee, b.deliveryFee, descending: true),
      };
      return c != 0 ? c : a.orderId.compareTo(b.orderId);
    });
    return list;
  }

  Map<String, Object?> toJson() => {
        'sort': sort.name,
        'maxKm': maxKm,
        'withinDays': withinDays,
        'maxKg': maxKg,
        'fitsTruck': fitsTruck,
        'minLeadDays': minLeadDays,
        'maxKmToPickup': maxKmToPickup,
        'maxKmFromDropoff': maxKmFromDropoff,
        'pickupFrom': pickupFrom == null ? null : _day(pickupFrom!),
        'pickupTo': pickupTo == null ? null : _day(pickupTo!),
      };

  static JobFilters fromJson(Map<String, dynamic> json) => JobFilters(
        sort: JobSort.values.firstWhere((s) => s.name == json['sort'], orElse: () => JobSort.soonest),
        maxKm: (json['maxKm'] as num?)?.toDouble(),
        withinDays: (json['withinDays'] as num?)?.toInt(),
        maxKg: (json['maxKg'] as num?)?.toDouble(),
        fitsTruck: json['fitsTruck'] == true,
        minLeadDays: (json['minLeadDays'] as num?)?.toInt(),
        maxKmToPickup: (json['maxKmToPickup'] as num?)?.toDouble(),
        maxKmFromDropoff: (json['maxKmFromDropoff'] as num?)?.toDouble(),
        pickupFrom: json['pickupFrom'] is String ? DateTime.tryParse(json['pickupFrom'] as String) : null,
        pickupTo: json['pickupTo'] is String ? DateTime.tryParse(json['pickupTo'] as String) : null,
      );

  static String _key() {
    final user = AuthService.currentUserData;
    return 'job_filters:${(user?['user_id'] ?? user?['id'])?.toString() ?? ''}';
  }

  /// The filters as the server saves them (`open-deliveries/filters/`,
  /// capstone ticket 09): shared by every manager and phone of the company,
  /// and `load.ready` notifications follow them.
  Map<String, Object?> toServer() => {
        'max_km': ?maxKm,
        'max_lead_days': ?withinDays,
        'min_lead_days': ?minLeadDays,
        'max_kg': ?maxKg,
        'max_km_to_pickup': ?maxKmToPickup,
        'max_km_from_dropoff': ?maxKmFromDropoff,
        if (pickupFrom != null) 'pickup_from': _day(pickupFrom!),
        if (pickupTo != null) 'pickup_to': _day(pickupTo!),
        if (fitsTruck) 'fits_my_vehicles': true,
        'sort': switch (sort) {
          JobSort.soonest => 'pickup_date',
          JobSort.shortest => 'distance',
          JobSort.heaviest => '-weight',
          JobSort.highestFee => '-fee',
        },
      };

  static JobFilters fromServer(Map<String, dynamic> json) {
    double? number(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
    int? whole(dynamic v) => number(v)?.toInt();
    return JobFilters(
      sort: switch (json['sort']) {
        'distance' => JobSort.shortest,
        '-weight' => JobSort.heaviest,
        '-fee' => JobSort.highestFee,
        _ => JobSort.soonest,
      },
      maxKm: number(json['max_km']),
      withinDays: whole(json['max_lead_days']),
      minLeadDays: whole(json['min_lead_days']),
      maxKg: number(json['max_kg']),
      fitsTruck: json['fits_my_vehicles'] == true,
      maxKmToPickup: number(json['max_km_to_pickup']),
      maxKmFromDropoff: number(json['max_km_from_dropoff']),
      pickupFrom: json['pickup_from'] is String ? DateTime.tryParse(json['pickup_from'] as String) : null,
      pickupTo: json['pickup_to'] is String ? DateTime.tryParse(json['pickup_to'] as String) : null,
    );
  }

  /// The company's saved filters from the server, else this phone's copy.
  static Future<JobFilters> load() async {
    final server = await LogisticsService.instance.fetchSavedFilters();
    final saved = server.data;
    if (server.success && saved != null && saved.values.any((v) => v != null)) {
      return fromServer(saved);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key());
      if (raw == null) return const JobFilters();
      return fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const JobFilters();
    }
  }

  /// Saved on the phone and on the server (for the whole company).
  Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(), jsonEncode(toJson()));
    } catch (_) {}
    final r = await LogisticsService.instance.saveFilters(toServer());
    if (!r.success) debugPrint('Saving filters on the server failed: ${r.message}');
  }
}

/// "Sort: Pickup date • Filters (2)" above the open deliveries.
class JobFiltersBar extends StatelessWidget {
  final JobFilters filters;
  final ValueChanged<JobFilters> onChanged;
  final double? biggestTruckKg;

  /// "Showing 3 of 8".
  final int shown;
  final int total;

  const JobFiltersBar({
    super.key,
    required this.filters,
    required this.onChanged,
    required this.shown,
    required this.total,
    this.biggestTruckKg,
  });

  @override
  Widget build(BuildContext context) {
    final active = filters.activeCount;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton.icon(
            onPressed: () => _openSheet(context),
            icon: const Icon(Icons.tune_rounded, size: 20),
            label: TrText(
              active == 0 ? 'Sort & filter' : 'Sort & filter ({n})',
              values: {'n': active},
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: LogisticsColors.dark,
              backgroundColor: active == 0 ? AppColors.surface : LogisticsColors.light,
              side: BorderSide(color: active == 0 ? LogisticsColors.border : LogisticsColors.dark),
              minimumSize: const Size(48, 44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            ),
          ),
          TrText(
            filters.sort.label,
            style: TextStyle(fontSize: 13, color: AppColors.textMuted, fontWeight: FontWeight.w600),
          ),
          if (active > 0)
            TrText(
              'Showing {shown} of {total}',
              values: {'shown': shown, 'total': total},
              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
        ],
      ),
    );
  }

  Future<void> _openSheet(BuildContext context) async {
    final result = await showModalBottomSheet<JobFilters>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (_) => _JobFiltersSheet(initial: filters, biggestTruckKg: biggestTruckKg),
    );
    if (result != null) onChanged(result);
  }
}

class _JobFiltersSheet extends StatefulWidget {
  final JobFilters initial;
  final double? biggestTruckKg;

  const _JobFiltersSheet({required this.initial, this.biggestTruckKg});

  @override
  State<_JobFiltersSheet> createState() => _JobFiltersSheetState();
}

class _JobFiltersSheetState extends State<_JobFiltersSheet> {
  late JobFilters _f = widget.initial;

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: TrText(text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.text)),
      );

  /// One row of choices; [value] null = "Any".
  Widget _choices<T>(List<(T?, String)> options, T? value, ValueChanged<T?> pick) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (v, label) in options)
            ChoiceChip(
              label: TrText(label),
              selected: v == value,
              onSelected: (_) => pick(v),
              selectedColor: LogisticsColors.light,
              side: BorderSide(color: v == value ? LogisticsColors.dark : Colors.grey.shade300),
              labelStyle: TextStyle(
                color: v == value ? LogisticsColors.dark : AppColors.text,
                fontWeight: v == value ? FontWeight.bold : FontWeight.normal,
              ),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final truck = widget.biggestTruckKg;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const TrText('Sort & filter jobs', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            _title('Sort by'),
            _choices<JobSort>([for (final s in JobSort.values) (s, s.label)], _f.sort,
                (v) => setState(() => _f = _f.copyWith(sort: v ?? JobSort.soonest))),
            _title('Distance (farm to buyer)'),
            _choices<double>([(null, 'Any'), (10.0, 'Up to 10 km'), (25.0, 'Up to 25 km'), (50.0, 'Up to 50 km'), (100.0, 'Up to 100 km')],
                _f.maxKm, (v) => setState(() => _f = _f.copyWith(maxKm: () => v))),
            _title('From your company address (straight line)'),
            TrText('Pickup area within', style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
            const SizedBox(height: 6),
            _choices<double>([(null, 'Any'), (10.0, '10 km'), (25.0, '25 km'), (50.0, '50 km')], _f.maxKmToPickup,
                (v) => setState(() => _f = _f.copyWith(maxKmToPickup: () => v))),
            const SizedBox(height: 8),
            TrText('Drop-off area within', style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
            const SizedBox(height: 6),
            _choices<double>([(null, 'Any'), (10.0, '10 km'), (25.0, '25 km'), (50.0, '50 km')], _f.maxKmFromDropoff,
                (v) => setState(() => _f = _f.copyWith(maxKmFromDropoff: () => v))),
            const SizedBox(height: 4),
            TrText(
              'As the crow flies, shorter than the road. Needs the map pin of your company address.',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            _title('Pickup date'),
            _choices<int>([(null, 'Any'), (0, 'Today'), (2, 'Within 3 days'), (6, 'Within 7 days')], _f.withinDays,
                (v) => setState(() => _f = _f.copyWith(withinDays: () => v))),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    final now = DateTime.now();
                    final range = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(now.year, now.month, now.day),
                      lastDate: DateTime(now.year + 1, now.month, now.day),
                      initialDateRange: _f.pickupFrom != null && _f.pickupTo != null
                          ? DateTimeRange(start: _f.pickupFrom!, end: _f.pickupTo!)
                          : null,
                    );
                    if (range != null) {
                      setState(() => _f = _f.copyWith(pickupFrom: () => range.start, pickupTo: () => range.end));
                    }
                  },
                  style: OutlinedButton.styleFrom(foregroundColor: LogisticsColors.dark, minimumSize: const Size(48, 44)),
                  icon: const Icon(Icons.date_range),
                  label: Text(_f.pickupFrom == null
                      ? context.tr('Choose dates')
                      : '${JobFilters._day(_f.pickupFrom!)} – ${JobFilters._day(_f.pickupTo ?? _f.pickupFrom!)}'),
                ),
                if (_f.pickupFrom != null)
                  TextButton(
                    onPressed: () => setState(() => _f = _f.copyWith(pickupFrom: () => null, pickupTo: () => null)),
                    child: const TrText('Any date'),
                  ),
              ],
            ),
            _title('Weight'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _choices<double>([(null, 'Any'), (500.0, 'Up to 500 kg'), (1000.0, 'Up to 1,000 kg'), (3000.0, 'Up to 3,000 kg')],
                    _f.maxKg, (v) => setState(() => _f = _f.copyWith(maxKg: () => v))),
                if (truck != null)
                  FilterChip(
                    label: TrText('Fits my biggest truck ({kg})', values: {'kg': formatKg(truck)}),
                    selected: _f.fitsTruck,
                    onSelected: (on) => setState(() => _f = _f.copyWith(fitsTruck: on)),
                    selectedColor: LogisticsColors.light,
                    checkmarkColor: LogisticsColors.dark,
                  ),
              ],
            ),
            _title('Lead time (days until pickup)'),
            _choices<int>([(null, 'Any'), (1, 'At least 1 day'), (2, 'At least 2 days'), (3, 'At least 3 days')],
                _f.minLeadDays, (v) => setState(() => _f = _f.copyWith(minLeadDays: () => v))),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => setState(() => _f = JobFilters(sort: _f.sort)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: LogisticsColors.dark,
                      minimumSize: const Size.fromHeight(50),
                    ),
                    child: const TrText('Clear filters'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context, _f),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: LogisticsColors.dark,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(50),
                    ),
                    child: const TrText('Show jobs', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
