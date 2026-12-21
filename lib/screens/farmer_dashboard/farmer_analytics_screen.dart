import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import '../../localization/app_phrases.dart';
import '../../services/farmer_insights_service.dart';

const Color _green = Color(0xFF2E7D32);

/// Sales analytics from the server (`GET analytics/`, capstone tickets 04
/// and 26): money and kilograms count on the day an Order was completed;
/// order counts on the day it was proposed.
class FarmerAnalyticsScreen extends StatefulWidget {
  const FarmerAnalyticsScreen({super.key});

  @override
  State<FarmerAnalyticsScreen> createState() => _FarmerAnalyticsScreenState();
}

enum _Range { days90, thisYear, lastYear }

class _FarmerAnalyticsScreenState extends State<FarmerAnalyticsScreen> {
  _Range _range = _Range.days90;
  bool _loading = true;
  String? _error;
  FarmerAnalytics? _data;

  final _peso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);

  @override
  void initState() {
    super.initState();
    _load();
  }

  ({DateTime? from, DateTime? to}) get _dates {
    final now = DateTime.now();
    return switch (_range) {
      _Range.days90 => (from: null, to: null),
      _Range.thisYear => (from: DateTime(now.year, 1, 1), to: now),
      _Range.lastYear => (from: DateTime(now.year - 1, 1, 1), to: DateTime(now.year - 1, 12, 31)),
    };
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final d = _dates;
    final r = await FarmerInsightsService.analytics(from: d.from, to: d.to);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _data = r.data;
      _error = r.error;
    });
  }

  String _kg(double kg) => '${kg % 1 == 0 ? kg.toStringAsFixed(0) : kg.toStringAsFixed(1)} kg';

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Colors.grey, size: 20),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
        titleSpacing: 0,
        title: const TrText('Sales analytics', style: TextStyle(color: _green, fontWeight: FontWeight.bold)),
      ),
      body: RefreshIndicator(
        color: _green,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in _Range.values)
                  ChoiceChip(
                    label: TrText(switch (r) {
                      _Range.days90 => 'Last 90 days',
                      _Range.thisYear => 'This year',
                      _Range.lastYear => 'Last year',
                    }),
                    selected: _range == r,
                    selectedColor: const Color(0xFFE8F5E9),
                    onSelected: (_) {
                      setState(() => _range = r);
                      _load();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator(color: _green)))
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    TrText(_error!, textAlign: TextAlign.center),
                    TextButton(onPressed: _load, child: const TrText('Try again')),
                  ],
                ),
              )
            else if (data != null) ...[
              if (data.from != null && data.to != null)
                Text(
                  '${DateFormat('MMM d, y').format(data.from!)} – ${DateFormat('MMM d, y').format(data.to!)}',
                  style: TextStyle(color: AppColors.textMuted),
                ),
              const SizedBox(height: 8),
              _totalsCard(data),
              const SizedBox(height: 16),
              if (data.byMonth.isNotEmpty) _monthsCard(data),
              const SizedBox(height: 16),
              if (data.byCrop.isNotEmpty) _cropsCard(data),
              const SizedBox(height: 12),
              TrText(
                'Sales count on the day an order was completed; order counts on the day it was proposed. '
                'Delivery fees are not included. "Expected" is accepted orders not completed yet, an estimate.',
                style: TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.35),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _card({required String title, required Widget child}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TrText(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 10),
            child,
          ],
        ),
      );

  Widget _stat(String label, String value) => SizedBox(
        width: 140,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TrText(label, style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
            const SizedBox(height: 2),
            Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: _green)),
          ],
        ),
      );

  Widget _totalsCard(FarmerAnalytics d) => _card(
        title: 'Totals',
        child: Wrap(
          spacing: 16,
          runSpacing: 12,
          children: [
            _stat('Sales', _peso.format(d.totals.revenue)),
            _stat('Sold', _kg(d.totals.kgSold)),
            _stat('Orders', '${d.totals.orders}'),
            _stat('Completed', '${d.totals.completed}'),
            _stat('Expected', _peso.format(d.totals.estimatedRevenue)),
            _stat('Active listings', '${d.activeListings}'),
          ],
        ),
      );

  Widget _monthsCard(FarmerAnalytics d) {
    final top = d.byMonth.map((m) => m.figures.revenue).fold<double>(0, (a, b) => b > a ? b : a);
    return _card(
      title: 'Sales by month',
      child: Column(
        children: [
          for (final m in d.byMonth)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(
                      () {
                        final p = DateTime.tryParse('${m.month}-01');
                        return p == null ? m.month : DateFormat('MMM y').format(p);
                      }(),
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: top <= 0 ? 0 : m.figures.revenue / top,
                        minHeight: 10,
                        backgroundColor: Colors.grey.shade200,
                        color: _green,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 96,
                    child: Text(_peso.format(m.figures.revenue), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _cropsCard(FarmerAnalytics d) => _card(
        title: 'By crop',
        child: Column(
          children: [
            for (final c in d.byCrop)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(c.farmName == null ? c.cropName : '${c.cropName} · ${c.farmName}'),
                subtitle: Text(context.trf('{orders} orders · {kg} sold', {'orders': c.figures.orders, 'kg': _kg(c.figures.kgSold)})),
                trailing: Text(_peso.format(c.figures.revenue), style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
          ],
        ),
      );
}
