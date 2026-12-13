import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../providers/cart_provider.dart';
import '../../services/crop_service.dart';
import '../../utils/crop_status.dart';
import 'crop_details_screen.dart';
import 'marketplace_widgets.dart';

/// Farmers' crop calendars, grouped by expected harvest month, so buyers can
/// plan orders ahead.
class CropCalendarTab extends StatelessWidget {
  final Future<List<CropData>> listingsFuture;
  final Future<void> Function() onRefresh;

  const CropCalendarTab({
    super.key,
    required this.listingsFuture,
    required this.onRefresh,
  });

  static const String _noDateGroup = 'Harvest date not set';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: const Text('Crop Calendar', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: false,
      ),
      body: RefreshIndicator(
        color: Colors.orange,
        onRefresh: onRefresh,
        child: FutureBuilder<List<CropData>>(
          future: listingsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const MarketplaceLoading(label: 'Loading crop calendars...');
            }
            if (snapshot.hasError) {
              return MarketplaceError(error: snapshot.error, onRetry: onRefresh);
            }
            final crops = snapshot.data ?? const <CropData>[];
            if (crops.isEmpty) {
              return const MarketplaceMessage(
                icon: Icons.event_busy,
                title: 'No crop schedules yet',
                message: 'When farmers list crops with planting and harvest dates, they will appear here.',
              );
            }
            return _buildCalendar(context, crops);
          },
        ),
      ),
    );
  }

  Widget _buildCalendar(BuildContext context, List<CropData> crops) {
    // Group by harvest month; crops without a harvest date go last.
    final groups = <String, List<CropData>>{};
    final monthStart = <String, DateTime>{};
    for (final crop in crops) {
      final key = crop.hasHarvestDate ? DateFormat('MMMM yyyy').format(crop.harvestDate) : _noDateGroup;
      groups.putIfAbsent(key, () => []).add(crop);
      if (crop.hasHarvestDate) {
        monthStart[key] = DateTime(crop.harvestDate.year, crop.harvestDate.month);
      }
    }
    final keys = groups.keys.toList()
      ..sort((a, b) {
        if (a == _noDateGroup) return 1;
        if (b == _noDateGroup) return -1;
        return monthStart[a]!.compareTo(monthStart[b]!);
      });
    for (final list in groups.values) {
      list.sort((a, b) => a.harvestDate.compareTo(b.harvestDate));
    }

    final counts = <CropStatus, int>{for (final s in CropStatus.values) s: 0};
    for (final crop in crops) {
      final s = CropStatusResolver.of(crop);
      counts[s] = counts[s]! + 1;
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        _StatusSummary(counts: counts),
        const SizedBox(height: 8),
        for (final key in keys) ...[
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 8),
            child: Row(
              children: [
                Text(
                  key,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: key == _noDateGroup ? Colors.grey[600] : Colors.green[700],
                  ),
                ),
                const SizedBox(width: 8),
                Text('${groups[key]!.length} crop${groups[key]!.length == 1 ? '' : 's'}',
                    style: TextStyle(color: Colors.grey[500], fontSize: 13)),
              ],
            ),
          ),
          for (final crop in groups[key]!) _CalendarItem(crop: crop),
        ],
      ],
    );
  }
}

class _StatusSummary extends StatelessWidget {
  final Map<CropStatus, int> counts;
  const _StatusSummary({required this.counts});

  @override
  Widget build(BuildContext context) {
    // "Not scheduled" only shows when some listing has no calendar at all.
    final shown = CropStatus.values
        .where((s) => s != CropStatus.unscheduled || (counts[s] ?? 0) > 0)
        .toList();
    return Row(
      children: [
        for (final status in shown)
          Expanded(
            child: Container(
              margin: EdgeInsets.only(right: status == shown.last ? 0 : 8),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              decoration: BoxDecoration(
                color: status.background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Text('${counts[status]}',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: status.color)),
                  const SizedBox(height: 2),
                  Text(status.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: status.color, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _CalendarItem extends StatelessWidget {
  final CropData crop;
  const _CalendarItem({required this.crop});

  @override
  Widget build(BuildContext context) {
    final status = CropStatusResolver.of(crop);
    final days = CropStatusResolver.daysToHarvest(crop);
    final fmt = DateFormat('MMM d, yyyy');

    String? countdown;
    if (days != null && status != CropStatus.ready) {
      countdown = days == 1 ? 'Harvest in 1 day' : 'Harvest in $days days';
    }

    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => CropDetailsScreen(crop: crop)),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border(left: BorderSide(color: status.color, width: 4)),
          boxShadow: [BoxShadow(color: Colors.grey.withValues(alpha: 0.1), spreadRadius: 1, blurRadius: 5)],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(width: 64, height: 64, child: CropPhoto(crop: crop, iconSize: 28)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(crop.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      ),
                      CropStatusBadge(status: status),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      crop.farmerName ?? crop.farmName ?? (crop.farmerVerified ? 'Verified farmer' : null),
                      crop.farmLocation,
                    ].whereType<String>().join(' • ').ifEmpty('Farmer details not shared yet'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.grey[600], fontSize: 12),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    CartProvider.unavailableLabel(crop) ?? '${BuyerFormat.kg(crop.availableKg)} available',
                    style: TextStyle(
                      color: CartProvider.unavailableLabel(crop) != null ? Colors.red[700] : Colors.grey[700],
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (!crop.hasPlantingDate && !crop.hasHarvestDate)
                    _DateRow(
                      icon: Icons.event_busy_outlined,
                      label: crop.growthStage.trim().isEmpty ? 'Schedule' : 'Latest update',
                      value: crop.growthStage.trim().isEmpty ? 'Not shared yet' : crop.growthStage.trim(),
                      color: crop.growthStage.trim().isEmpty ? Colors.grey[500] : status.color,
                    )
                  else ...[
                    _DateRow(
                      icon: Icons.grass,
                      label: 'Planted',
                      value: crop.hasPlantingDate ? fmt.format(crop.plantingDate) : 'Not shared',
                    ),
                    _DateRow(
                      icon: Icons.agriculture,
                      label: 'Expected harvest',
                      value: crop.hasHarvestDate ? fmt.format(crop.harvestDate) : 'Not shared',
                      emphasize: true,
                      color: status.color,
                    ),
                  ],
                  if (countdown != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(countdown,
                          style: TextStyle(color: status.color, fontSize: 11.5, fontWeight: FontWeight.w600)),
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

class _DateRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool emphasize;
  final Color? color;

  const _DateRow({
    required this.icon,
    required this.label,
    required this.value,
    this.emphasize = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Icon(icon, size: 14, color: color ?? Colors.grey[600]),
          const SizedBox(width: 6),
          Text('$label: ', style: TextStyle(fontSize: 12, color: Colors.grey[700])),
          Flexible(
            child: Text(
              value,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: emphasize ? FontWeight.bold : FontWeight.w500,
                color: color ?? Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

extension on String {
  /// This text, or [fallback] when it is empty.
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
