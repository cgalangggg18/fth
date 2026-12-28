import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../localization/app_phrases.dart';
import '../../services/buyer_order_service.dart';
import 'buyer_header.dart';
import 'marketplace_widgets.dart';
import '../../widgets/ask_text_dialog.dart';
import '../../widgets/more_info.dart';
import '../../widgets/strike_card.dart';

/// The buyer's standing (GET /api/businesses/strikes/): their Violations with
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

  /// The Violation whose review request is being sent.
  int? _sending;

  Future<void> _askReview(BuyerStrike s) async {
    final id = s.id;
    if (id == null || _sending != null) return;
    final reason = await askTextDialog(
      context,
      title: 'Ask for a review',
      hint: 'Why do you think this Violation was a mistake?',
      accent: BuyerColors.orange,
    );
    if (reason == null || !mounted) return;
    setState(() => _sending = id);
    final result = await BuyerOrderService.instance.askStrikeReview(id, reason);
    if (!mounted) return;
    setState(() => _sending = null);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: TrText(result.success ? 'Sent. Staff will look at this Violation again.' : result.message),
        backgroundColor: result.success ? null : Colors.red.shade700,
      ));
    if (result.success) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: buyerAppBar(title: 'Violations', subtitle: 'Your standing as a buyer', showBack: true),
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
                    title: 'Couldn\'t load your Violations',
                    message: result?.message ?? 'Please try again.',
                    action: TextButton(
                      onPressed: _reload,
                      child: const TrText('Try again', style: TextStyle(color: BuyerColors.dark)),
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
                    decoration: BoxDecoration(color: AppColors.pale(Colors.red.shade50), borderRadius: BorderRadius.circular(14)),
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
                            '• ${b.orderId == null ? '' : '#${b.orderId} '}${b.cropName}${b.nextStep == null ? '' : ': ${b.nextStep}'}',
                            style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.red.shade800)),
                          ),
                      ],
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: standing.activeCount == 0 ? AppColors.pale(BuyerColors.cream) : Colors.red.shade50,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        standing.activeCount == 0 ? Icons.verified_outlined : Icons.warning_amber_rounded,
                        color: standing.activeCount == 0 ? BuyerColors.dark : Colors.red.shade700,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TrText(
                          standing.activeCount == 0
                              ? 'No Violations. Farmers see a good record when you order.'
                              : 'Farmers see your Violations before they accept an order.',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const MoreInfo(
                  summary: 'When is a Violation added?',
                  icon: Icons.help_outline,
                  color: BuyerColors.orange,
                  details: [
                    'A Violation is added when you withdraw an order less than 24 hours before its delivery date, '
                        'or pay more than 24 hours after it arrives.',
                  ],
                ),
                const SizedBox(height: 12),
                for (final s in standing.strikes)
                  StrikeCard(
                    strike: s,
                    accent: BuyerColors.dark,
                    sending: _sending != null && _sending == s.id,
                    onAskReview: () => _askReview(s),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
