import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:intl/intl.dart';
import '../../localization/app_phrases.dart';
import '../../services/buyer_order_service.dart';
import 'buyer_header.dart';
import 'marketplace_widgets.dart';
import '../../widgets/more_info.dart';

/// The buyer's standing (GET /api/businesses/strikes/): their Strikes with
/// the reason for each, and any Order closed as Unpaid that keeps them from
/// sending new orders.
class BuyerStrikesScreen extends StatefulWidget {
  const BuyerStrikesScreen({super.key});

  @override
  State<BuyerStrikesScreen> createState() => _BuyerStrikesScreenState();
}

class _BuyerStrikesScreenState extends State<BuyerStrikesScreen> {
  late Future<BuyerResult<BuyerStanding>> _load = _fetch();

  Future<BuyerResult<BuyerStanding>> _fetch() => BuyerOrderService.instance.fetchStanding();

  Future<void> _reload() async {
    setState(() => _load = _fetch());
    await _load;
  }

  static final DateFormat _date = DateFormat('MMM d, y');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: buyerAppBar(title: 'Strikes', subtitle: 'Your standing as a buyer', showBack: true),
      body: RefreshIndicator(
        color: BuyerColors.orange,
        onRefresh: _reload,
        child: FutureBuilder<BuyerResult<BuyerStanding>>(
          future: _load,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator(color: BuyerColors.orange));
            }
            final result = snap.data;
            if (result == null || !result.success || result.data == null) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: 80),
                  MarketplaceMessage(
                    icon: Icons.cloud_off_outlined,
                    title: 'Couldn\'t load your Strikes',
                    message: result?.message ?? 'Please try again.',
                    action: TextButton(
                      onPressed: _reload,
                      child: const TrText('Try again', style: TextStyle(color: BuyerColors.orange)),
                    ),
                  ),
                ],
              );
            }
            final standing = result.data!;
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (standing.blocked)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(color: AppColors.pale(Colors.red.shade50), borderRadius: BorderRadius.circular(12)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TrText(
                          'You can\'t send new orders right now',
                          style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.ink(Colors.red.shade800)),
                        ),
                        const SizedBox(height: 4),
                        TrText(
                          'An earlier order was closed as Unpaid. Contact the FTH team to settle it.',
                          style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.red.shade800)),
                        ),
                        for (final b in standing.unpaidBlocks)
                          Text(
                            '• ${b.orderId == null ? '' : '#${b.orderId} '}${b.cropName}',
                            style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.red.shade800)),
                          ),
                      ],
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: standing.strikes.isEmpty ? AppColors.pale(BuyerColors.cream) : Colors.red.shade50,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        standing.strikes.isEmpty ? Icons.verified_outlined : Icons.warning_amber_rounded,
                        color: standing.strikes.isEmpty ? BuyerColors.dark : Colors.red.shade700,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TrText(
                          standing.strikes.isEmpty
                              ? 'No Strikes. Farmers see a good record when you order.'
                              : 'Farmers see your Strikes before they accept an order.',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const MoreInfo(
                  summary: 'When is a Strike added?',
                  icon: Icons.help_outline,
                  color: BuyerColors.orange,
                  details: [
                    'A Strike is added when you withdraw an order less than 24 hours before its delivery date, '
                        'or pay more than 24 hours after it arrives.',
                  ],
                ),
                const SizedBox(height: 12),
                for (final s in standing.strikes)
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: Colors.grey.shade200),
                    ),
                    child: ListTile(
                      leading: Icon(Icons.flag_outlined, color: AppColors.ink(Colors.orange.shade900)),
                      title: TrText(s.label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                      subtitle: Text(
                        [
                          if (s.orderId != null) context.trf('Order #{id}', {'id': s.orderId}),
                          if (s.createdAt != null) _date.format(s.createdAt!),
                          if (s.note.isNotEmpty) s.note,
                        ].join(' • '),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
