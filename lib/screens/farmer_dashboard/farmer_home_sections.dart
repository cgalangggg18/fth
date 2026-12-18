import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../models/farmer_listing_model.dart';
import '../../models/farmer_order_model.dart';
import '../../services/farmer_service.dart';
import '../../services/notification_service.dart';
import 'farmer_orders_tab.dart';
import 'form_back_guard.dart';
import 'sales_report_screen.dart';
import '../../localization/app_phrases.dart';
import '../../services/payout_service.dart';
import '../payouts_screen.dart';

// Compact Home sections of the farmer dashboard. Everything shown here is
// computed from the farmer's real listings, orders and crop calendars.

const Color _primaryGreen = Color(0xFF4CAF50);
const Color _darkGreen = Color(0xFF2E7D32);
const Color _lightGreenBg = Color(0xFFE8F5E9);

final NumberFormat _pesoWhole = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 0);
final NumberFormat _kg = NumberFormat.decimalPattern('en_PH');

const TextStyle _sectionLabel = TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.bold,
  color: Colors.grey,
  letterSpacing: 0.8,
);

// --- Sales summary --------------------------------------------------------

/// Value and kg of the orders received (pending ones too), for Home.
class SalesTotals {
  final double revenueThisMonth;
  final double revenueAllTime;
  final double kgOrdered;
  final int openOrders;

  /// Non-cancelled orders whose total the server didn't send.
  final int ordersWithoutTotal;

  /// Non-cancelled orders with no creation date (not in "this month").
  final int ordersWithoutDate;

  const SalesTotals({
    required this.revenueThisMonth,
    required this.revenueAllTime,
    required this.kgOrdered,
    required this.openOrders,
    required this.ordersWithoutTotal,
    required this.ordersWithoutDate,
  });

  /// Totals over non-cancelled orders, delivered or not, by the day they
  /// were placed. So Home shows them as orders received, not as sales: the
  /// monthly sales report counts only delivered or paid orders.
  factory SalesTotals.from(List<FarmerOrderModel> orders, {DateTime? now}) {
    final today = now ?? DateTime.now();
    double month = 0, all = 0, kg = 0;
    int open = 0, noTotal = 0, noDate = 0;
    for (final o in orders) {
      if (o.isCancelled) continue;
      if (o.statusGroup == OrderStatusGroup.open) open++;
      if (o.quantityKg != null) kg += o.quantityKg!;
      final total = o.totalPayment;
      if (total == null) {
        noTotal++;
        continue;
      }
      all += total;
      final created = o.createdAt;
      if (created == null) {
        noDate++;
      } else if (created.year == today.year && created.month == today.month) {
        month += total;
      }
    }
    return SalesTotals(
      revenueThisMonth: month,
      revenueAllTime: all,
      kgOrdered: kg,
      openOrders: open,
      ordersWithoutTotal: noTotal,
      ordersWithoutDate: noDate,
    );
  }
}

/// Value and kg of the orders received, and open orders, from the farmer's
/// real orders. Shows dashes with a retry when orders couldn't be loaded,
/// never guesses. Its button opens the monthly sales report.
class SalesSummaryCard extends StatelessWidget {
  final FarmerOrdersController controller;
  final VoidCallback onOpenOrders;

  /// True when Home is filtered to one farm: orders are not, so say so.
  final bool showsAllFarms;

  const SalesSummaryCard({
    super.key,
    required this.controller,
    required this.onOpenOrders,
    this.showsAllFarms = false,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final ready = controller.loadedOnce;
        final failed = !ready && controller.error != null;
        final totals = ready ? SalesTotals.from(controller.orders) : null;
        final placeholder = failed ? '—' : '…';

        final notes = <String>[
          if (totals != null && totals.ordersWithoutTotal > 0)
            '${totals.ordersWithoutTotal} order(s) have no total yet and are not counted.',
          if (totals != null && totals.ordersWithoutDate > 0)
            '${totals.ordersWithoutDate} order(s) have no date and only count in all time.',
          if (ready && controller.hasMore) 'Based on the ${controller.orders.length} orders loaded so far.',
        ];

        return Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 12, offset: const Offset(0, 4)),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onOpenOrders,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // One Expanded text, so a large Font Size cuts it with "..." instead of overflowing.
                        Expanded(
                          child: Text.rich(
                            TextSpan(children: [
                              // Not "sales": these count pending orders too.
                              const TextSpan(text: 'ORDERS RECEIVED'),
                              if (showsAllFarms)
                                TextSpan(text: '  • all farms', style: _sectionLabel.copyWith(letterSpacing: 0.2)),
                            ]),
                            style: _sectionLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (controller.isLoading && ready)
                          const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 1.5, color: _primaryGreen),
                          ),
                        const Icon(Icons.chevron_right, size: 18, color: _primaryGreen),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _stat(
                          'This month',
                          totals != null ? _pesoWhole.format(totals.revenueThisMonth) : placeholder,
                          _primaryGreen,
                        ),
                        _divider(),
                        _stat(
                          'All time',
                          totals != null ? _pesoWhole.format(totals.revenueAllTime) : placeholder,
                          _darkGreen,
                        ),
                        _divider(),
                        _stat(
                          'Kg ordered',
                          totals != null ? _kg.format(totals.kgOrdered) : placeholder,
                          Colors.blueGrey.shade700,
                        ),
                        _divider(),
                        _stat(
                          'Open orders',
                          totals != null ? '${totals.openOrders}' : placeholder,
                          Colors.orange.shade800,
                        ),
                      ],
                    ),
                    if (failed) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(Icons.cloud_off_rounded, size: 14, color: Colors.red.shade400),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TrText(
                              'Couldn\'t load orders. ${controller.error}',
                              style: TextStyle(fontSize: 12, color: Colors.red.shade700),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          TextButton(
                            onPressed: controller.isLoading ? null : controller.reload,
                            child: TrText(controller.isLoading ? 'Loading…' : 'Retry'),
                          ),
                        ],
                      ),
                    ] else if (ready && controller.error != null) ...[
                      const SizedBox(height: 6),
                      TrText(
                        'Last refresh failed. Showing your last loaded orders.',
                        style: TextStyle(fontSize: 12, color: Colors.amber.shade900),
                      ),
                    ],
                    for (final note in notes) ...[
                      const SizedBox(height: 4),
                      TrText(note, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                    ],
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _buildReportButton(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Opens the monthly sales report on top of the dashboard, so Back returns
  /// to Home as it was. It shares this card's orders.
  Widget _buildReportButton(BuildContext context) {
    return Material(
      color: _lightGreenBg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => SalesReportScreen(controller: controller)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          child: Row(
            children: [
              const Icon(Icons.bar_chart_rounded, size: 22, color: _darkGreen),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const TrText(
                      'Monthly sales report',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: _darkGreen),
                    ),
                    TrText(
                      'Delivered or paid sales, top crops and net after expenses',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: _darkGreen),
            ],
          ),
        ),
      ),
    );
  }

  Widget _divider() => Container(width: 1, height: 30, color: Colors.grey.shade200);

  Widget _stat(String label, String value, Color color) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: TrText(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color)),
            ),
            const SizedBox(height: 2),
            TrText(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Needs attention -------------------------------------------------------

class AttentionItem {
  /// Unique per item; used to show a spinner on the right row.
  final String key;
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final String actionLabel;

  /// The button's work. The row shows a spinner until it completes.
  final Future<void> Function() onAction;

  const AttentionItem({
    required this.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
  });
}

/// Things the farmer should act on. The caller hides it when [items] is empty.
class NeedsAttentionSection extends StatefulWidget {
  final List<AttentionItem> items;

  /// Rows shown before "Show more".
  final int collapsedCount;

  const NeedsAttentionSection({super.key, required this.items, this.collapsedCount = 4});

  @override
  State<NeedsAttentionSection> createState() => _NeedsAttentionSectionState();
}

class _NeedsAttentionSectionState extends State<NeedsAttentionSection> {
  final Set<String> _busy = {};
  bool _expanded = false;

  Future<void> _run(AttentionItem item) async {
    if (_busy.contains(item.key)) return;
    setState(() => _busy.add(item.key));
    try {
      await item.onAction();
    } finally {
      if (mounted) setState(() => _busy.remove(item.key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final hidden = items.length - widget.collapsedCount;
    final shown = _expanded || hidden <= 0 ? items : items.take(widget.collapsedCount).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const TrText(
              'Needs attention',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(10)),
              child: TrText(
                '${items.length}',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.orange.shade800),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Column(
            children: [
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0) Divider(height: 1, color: Colors.grey.shade200),
                _buildRow(shown[i]),
              ],
              if (hidden > 0) ...[
                Divider(height: 1, color: Colors.grey.shade200),
                TextButton(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  child: TrText(
                    _expanded ? 'Show less' : 'Show $hidden more',
                    style: const TextStyle(color: _darkGreen, fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRow(AttentionItem item) {
    final busy = _busy.contains(item.key);
    // With a large Font Size the button moves under the text, so the crop
    // name in the title is not squeezed to "Sold out: Yel...".
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;

    final icon = Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: item.color.withValues(alpha: 0.12), shape: BoxShape.circle),
      child: Icon(item.icon, size: 18, color: item.color),
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TrText(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.black87),
        ),
        const SizedBox(height: 2),
        TrText(item.subtitle, style: TextStyle(fontSize: 12, color: Colors.grey.shade700, height: 1.25)),
      ],
    );
    // At least 48 px tall, so it is easy to hit with a thumb.
    final action = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: busy
          ? const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: Center(
                widthFactor: 1,
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: _primaryGreen),
                ),
              ),
            )
          : OutlinedButton(
              onPressed: () => _run(item),
              style: OutlinedButton.styleFrom(
                foregroundColor: item.color,
                side: BorderSide(color: item.color.withValues(alpha: 0.6)),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: const Size(64, 48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: TrText(
                item.actionLabel,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
            ),
    );

    if (largeText) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [icon, const SizedBox(width: 10), Expanded(child: text)],
            ),
            const SizedBox(height: 8),
            action,
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      child: Row(
        children: [
          icon,
          const SizedBox(width: 10),
          Expanded(child: text),
          const SizedBox(width: 6),
          // The button never takes more than about a third of the row.
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 124), child: action),
        ],
      ),
    );
  }
}

// --- Upcoming harvests -----------------------------------------------------

class UpcomingHarvest {
  final FarmerListingModel listing;
  final HarvestTiming timing;
  const UpcomingHarvest(this.listing, this.timing);
}

/// Horizontal strip of listings whose harvest is under way or within the
/// next 60 days, from their crop calendars.
class UpcomingHarvestsStrip extends StatelessWidget {
  final List<UpcomingHarvest> harvests;
  final ValueChanged<FarmerListingModel> onOpen;

  const UpcomingHarvestsStrip({super.key, required this.harvests, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const TrText(
          'Upcoming harvests',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
        ),
        const SizedBox(height: 2),
        TrText('From your crop calendars, next 60 days', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
        const SizedBox(height: 10),
        SizedBox(
          // Taller and wider cards for large text, so nothing is cut off.
          height: 24 + MediaQuery.textScalerOf(context).scale(88),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: harvests.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) => _buildCard(
              harvests[i],
              width: MediaQuery.textScalerOf(context).scale(150).clamp(150, 220).toDouble(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCard(UpcomingHarvest h, {required double width}) {
    final underway = h.timing.phase == HarvestPhase.now || h.timing.phase == HarvestPhase.started;
    final accent = underway ? _darkGreen : Colors.orange.shade800;
    return SizedBox(
      width: width,
      child: Material(
        color: underway ? _lightGreenBg : Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => onOpen(h.listing),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: underway ? _primaryGreen.withValues(alpha: 0.5) : Colors.grey.shade200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    TrText(h.listing.cropEmoji, style: const TextStyle(fontSize: 22)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TrText(
                        h.listing.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.black87),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                TrText(
                  h.timing.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: accent),
                ),
                const SizedBox(height: 2),
                TrText(
                  h.timing.dateLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// --- Farm filter chip -------------------------------------------------------

class FarmFilterChip extends StatelessWidget {
  final String farmName;
  final VoidCallback onClear;

  const FarmFilterChip({super.key, required this.farmName, required this.onClear});

  @override
  Widget build(BuildContext context) {
    return InputChip(
      avatar: const Icon(Icons.landscape_outlined, size: 16, color: _darkGreen),
      label: TrText(
        'Showing: $farmName',
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _darkGreen),
      ),
      backgroundColor: _lightGreenBg,
      side: BorderSide(color: _primaryGreen.withValues(alpha: 0.4)),
      deleteIcon: const Icon(Icons.close, size: 16, color: _darkGreen),
      deleteButtonTooltipMessage: 'Show all farms',
      onDeleted: onClear,
    );
  }
}

// --- Restock dialog ----------------------------------------------------------

/// Asks for the new available stock and saves it on the server. Returns true
/// once saved; stays open with the server's message when saving fails.
Future<bool> showRestockDialog(BuildContext context, FarmerListingModel listing) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => _RestockDialog(listing: listing),
  );
  return saved == true;
}

class _RestockDialog extends StatefulWidget {
  final FarmerListingModel listing;
  const _RestockDialog({required this.listing});

  @override
  State<_RestockDialog> createState() => _RestockDialogState();
}

class _RestockDialogState extends State<_RestockDialog> {
  final TextEditingController _ctrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = double.tryParse(_ctrl.text.trim().replaceAll(',', ''));
    if (value == null || value <= 0) {
      setState(() => _error = 'Enter the kg you have available now (more than 0).');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await FarmerService().updateListingWithMessage(widget.listing.listingId, availableStockKg: value);
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = result.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.listing;
    final dialog = AlertDialog(
      title: TrText('Update stock: ${l.title}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TrText(
            'Currently ${_kg.format(l.availableStockKg)} kg available. Enter the total kg buyers can order now.',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            autofocus: true,
            enabled: !_saving,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            decoration: InputDecoration(
              labelText: 'Available stock',
              suffixText: 'kg',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onSubmitted: (_) {
              if (!_saving) _save();
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            TrText(_error!, style: const TextStyle(fontSize: 12, color: Colors.red, fontWeight: FontWeight.bold)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const TrText('Cancel'),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          style: ElevatedButton.styleFrom(
            backgroundColor: _primaryGreen,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: _saving
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const TrText('Save', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
    // Back waits while saving and asks first if a number was typed.
    return FormBackGuard(
      saving: _saving,
      hasChanges: () => _ctrl.text.trim().isNotEmpty,
      child: dialog,
    );
  }
}


/// Home: money paid out and on its way to the farmer's GCash number
/// (GET /api/farmers/payouts/), or a reminder to add the number. Opens the
/// Payouts screen. Hidden while loading and when it can't be loaded.
/// Loads again whenever [refreshCount] changes (pull to refresh).
class PayoutsSummaryCard extends StatefulWidget {
  final int refreshCount;

  const PayoutsSummaryCard({super.key, this.refreshCount = 0});

  @override
  State<PayoutsSummaryCard> createState() => _PayoutsSummaryCardState();
}

class _PayoutsSummaryCardState extends State<PayoutsSummaryCard> {
  static const Color _green = Color(0xFF2E7D32);
  static final NumberFormat _peso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);

  PayoutSummary? _summary;
  bool? _hasNumber;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PayoutsSummaryCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _load();
  }

  Future<void> _load() async {
    final (p, n) = await (PayoutService.farmer.fetchPayouts(), PayoutService.farmer.fetchNumber()).wait;
    if (!mounted) return;
    setState(() {
      if (p.success) _summary = p.data;
      if (n.success) _hasNumber = n.data?.gcashNumber != null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    if (summary == null) return const SizedBox.shrink();
    final noNumber = _hasNumber == false;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const PayoutsScreen(role: PayoutRole.farmer, accent: _green, light: Color(0xFFE8F5E9)),
              ),
            );
            if (mounted) _load();
          },
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: noNumber ? Colors.orange.shade300 : Colors.grey.shade200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.account_balance_wallet_outlined, color: _green),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: TrText('Payouts', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    Icon(Icons.chevron_right, color: Colors.grey.shade500),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _amount('Paid out', summary.paidOutTotal, _green)),
                    Expanded(child: _amount('On the way', summary.upcomingTotal, Colors.blue.shade700)),
                  ],
                ),
                if (noNumber) ...[
                  const SizedBox(height: 10),
                  TrText(
                    "Add your GCash number so buyers' payments can reach you.",
                    style: TextStyle(fontSize: 12.5, color: Colors.orange.shade900, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _amount(String label, double value, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TrText(label, style: const TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 2),
          Text(_peso.format(value), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: color)),
        ],
      );
}
