import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/buyer_order.dart';
import '../../providers/order_provider.dart';
import '../../services/crop_service.dart';
import '../../utils/delivery_estimate.dart' show orderStopped;
import 'buy_again.dart' show buyerOrderNames;
import 'crop_watchlist.dart';
import 'marketplace_widgets.dart';
import '../../localization/app_phrases.dart';
import '../../widgets/more_info.dart';
import '../../widgets/app_header.dart';
import '../../utils/capitalize_input.dart';

/// Profile → Spend summary & watchlist:
/// * this month's procurement (total spend, total kg, top crops), from the
///   buyer's real orders (cancelled ones excluded);
/// * the crop watchlist ("Peanut", "Tomato", "Rice"): new On sale / Pre-order
///   listings of those crops become alerts in the bell.
class BuyerSpendSummaryScreen extends StatefulWidget {
  const BuyerSpendSummaryScreen({super.key});

  @override
  State<BuyerSpendSummaryScreen> createState() => _BuyerSpendSummaryScreenState();
}

class _BuyerSpendSummaryScreenState extends State<BuyerSpendSummaryScreen> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Provider.of<OrderProvider>(context, listen: false).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final orders = context.watch<OrderProvider>();
    return Scaffold(
      backgroundColor: AppColors.pale(BuyerColors.cream),
      appBar: pageAppBar(
          title: 'Spend summary & watchlist',
        ),
      body: RefreshIndicator(
        color: BuyerColors.orange,
        onRefresh: orders.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            _MonthlySpendCard(
              orders: orders,
              month: _month,
              onPrevious: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
              onNext: _month.isBefore(DateTime(DateTime.now().year, DateTime.now().month))
                  ? () => setState(() => _month = DateTime(_month.year, _month.month + 1))
                  : null,
            ),
            const SizedBox(height: 16),
            const _WatchlistCard(),
          ],
        ),
      ),
    );
  }
}

class _MonthlySpendCard extends StatelessWidget {
  final OrderProvider orders;
  final DateTime month;
  final VoidCallback onPrevious;
  final VoidCallback? onNext;

  const _MonthlySpendCard({required this.orders, required this.month, required this.onPrevious, required this.onNext});

  @override
  Widget build(BuildContext context) {
    final inMonth = <BuyerOrder>[
      for (final o in orders.orders)
        if (!orderStopped(o) &&
            o.createdAt != null &&
            o.createdAt!.toLocal().year == month.year &&
            o.createdAt!.toLocal().month == month.month)
          o,
    ];
    double spend = 0;
    double kg = 0;
    final kgByCrop = <String, double>{};
    for (final o in inMonth) {
      final q = o.quantityKg ?? 0;
      final total = o.total ?? ((o.pricePerKg ?? 0) * q);
      spend += total;
      kg += q;
      final name = buyerOrderNames(o, listings: CropService.lastMarketplaceListings).title;
      kgByCrop[name] = (kgByCrop[name] ?? 0) + q;
    }
    final top = kgByCrop.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [BuyerColors.orange, Color(0xFFFFA726)]),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                onPressed: onPrevious,
                icon: const Icon(Icons.chevron_left, color: BuyerColors.onOrange),
              ),
              Expanded(
                child: TrText(
                  'Monthly Spend • ${DateFormat('MMMM yyyy').format(month)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: BuyerColors.onOrange, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: onNext,
                icon: Icon(Icons.chevron_right, color: onNext == null ? Colors.black26 : BuyerColors.onOrange),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (orders.isLoading && !orders.hasLoaded)
            const LinearProgressIndicator(color: BuyerColors.onOrange, backgroundColor: Colors.black12)
          else ...[
            Row(
              children: [
                Expanded(child: _stat('Total spend', BuyerFormat.peso(spend))),
                Expanded(child: _stat('Total ordered', BuyerFormat.kg(kg))),
                Expanded(child: _stat('Orders', '${inMonth.length}')),
              ],
            ),
            const SizedBox(height: 12),
            const TrText('Top crops', style: TextStyle(color: BuyerColors.onOrange, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            if (top.isEmpty)
              const TrText('No orders this month.', style: TextStyle(color: BuyerColors.onOrange))
            else
              for (final e in top.take(3))
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(
                    children: [
                      Expanded(child: Text(context.cropName(e.key), style: const TextStyle(color: BuyerColors.onOrange))),
                      TrText(BuyerFormat.kg(e.value), style: const TextStyle(color: BuyerColors.onOrange)),
                    ],
                  ),
                ),
            if (orders.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TrText(orders.error!, style: const TextStyle(color: BuyerColors.onOrange, fontSize: 12)),
              ),
            const SizedBox(height: 6),
            const TrText(
              'Cancelled orders are not counted. Amounts are at the order prices; delivery fees are separate.',
              style: TextStyle(color: BuyerColors.onOrange, fontSize: 11.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stat(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: TrText(value, style: const TextStyle(color: BuyerColors.onOrange, fontSize: 16, fontWeight: FontWeight.bold)),
          ),
          TrText(label, style: const TextStyle(color: BuyerColors.onOrange, fontSize: 11.5)),
        ],
      );
}

class _WatchlistCard extends StatelessWidget {
  const _WatchlistCard();

  Future<void> _add(BuildContext context) async {
    final suggestions = {
      for (final c in CropService.lastMarketplaceListings) c.name.trim(),
    }.where((n) => n.isNotEmpty).toList()
      ..sort();
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const TrText('Watch a crop'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              inputFormatters: [CapitalizeInput.words],
              controller: controller,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(hintText: 'e.g. Peanut, Tomato, Rice'),
            ),
            if (suggestions.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in suggestions.take(12))
                    ActionChip(label: TrText(s), onPressed: () => Navigator.pop(dialogContext, s)),
                ],
              ),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const TrText('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const TrText('Watch', style: TextStyle(color: BuyerColors.dark, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name != null && name.trim().isNotEmpty) await CropWatchlist.instance.add(name);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CropWatchlist.instance,
      builder: (context, _) {
        final names = CropWatchlist.instance.names;
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(20)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.notifications_active_outlined, color: BuyerColors.dark),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: TrText('Harvest watchlist', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  ),
                  IconButton(
                    tooltip: 'Watch a crop',
                    onPressed: () => _add(context),
                    icon: const Icon(Icons.add_circle_outline, color: BuyerColors.dark),
                  ),
                ],
              ),
              const MoreInfo(
                summary: 'How watching a crop works',
                boxed: false,
                color: BuyerColors.orange,
                details: [
                  'You get an alert in the bell when a new On sale or Pre-order listing of a watched crop appears '
                      '(checked whenever the marketplace loads).',
                ],
              ),
              const SizedBox(height: 10),
              if (names.isEmpty)
                TrText('No watched crops yet.', style: TextStyle(color: AppColors.textMuted))
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final n in names)
                      InputChip(
                        label: TrText(n),
                        backgroundColor: AppColors.pale(BuyerColors.cream),
                        onDeleted: () => CropWatchlist.instance.remove(n),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}
