import 'dart:async';
import 'package:farmm/theme/app_theme.dart';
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
import '../../utils/crop_photos.dart';
import '../../widgets/app_header.dart';
import '../../services/payout_service.dart';
import '../payouts_screen.dart';
export '../../widgets/needs_attention.dart';

// Compact Home sections of the farmer dashboard. Everything shown here is
// computed from the farmer's real listings, orders and crop calendars.

const Color _primaryGreen = Color(0xFF2E7D32);
const Color _darkGreen = Color(0xFF2E7D32);
const Color _lightGreenBg = Color(0xFFE8F5E9);

final NumberFormat _pesoWhole = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 0);
final NumberFormat _kg = NumberFormat.decimalPattern('en_PH');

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

  /// The boxes under the total (stock value and listings).
  final Widget boxes;

  const SalesSummaryCard({
    super.key,
    required this.controller,
    required this.onOpenOrders,
    this.showsAllFarms = false,
    required this.boxes,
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

        final money = totals != null ? _pesoWhole.format(totals.revenueThisMonth) : placeholder;
        return Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(color: AppColors.text.withValues(alpha: 0.10), blurRadius: 20, offset: const Offset(0, 6)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: onOpenOrders,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        // Not "sales": these count pending orders too.
                        Flexible(
                          child: TrText(
                            showsAllFarms ? 'Orders received this month, all farms' : 'Orders received this month',
                            style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                          ),
                        ),
                        if (controller.isLoading && ready) ...[
                          const SizedBox(width: 8),
                          const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 1.5, color: _primaryGreen),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              money,
                              style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: AppColors.text, height: 1.15),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (totals != null)
                          Expanded(
                            child: TrText(
                              '{n} open orders',
                              values: {'n': totals.openOrders},
                              textAlign: TextAlign.end,
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.strong),
                            ),
                          ),
                        Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.strong),
                      ],
                    ),
                    if (totals != null) ...[
                      const SizedBox(height: 4),
                      TrText(
                        'All time {total} · {kg} kg ordered',
                        values: {'total': _pesoWhole.format(totals.revenueAllTime), 'kg': _kg.format(totals.kgOrdered)},
                        style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
              if (failed) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.cloud_off_rounded, size: 16, color: Colors.red.shade700),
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
                TrText(note, style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              ],
              const SizedBox(height: 14),
              boxes,
            ],
          ),
        );
      },
    );
  }
}

/// A pale box with one number on the Home money card.
class HomeStatBox extends StatelessWidget {
  final String label;
  final String value;
  final String? note;

  const HomeStatBox({super.key, required this.label, required this.value, this.note});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TrText(label, style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: AppColors.strong)),
            ),
            if (note != null) ...[
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: TrText(note!, style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              ),
            ],
          ],
        ),
      );
}

/// Opens the monthly sales report on top of the dashboard, so Back returns
/// to Home as it was. It shares Home's orders.
class SalesReportButton extends StatelessWidget {
  final FarmerOrdersController controller;

  const SalesReportButton({super.key, required this.controller});

  @override
  Widget build(BuildContext context) => HomeRow(
        icon: Icons.bar_chart_rounded,
        title: 'Monthly sales report',
        subtitle: 'Delivered or paid sales, top crops and net after expenses',
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => SalesReportScreen(controller: controller)),
        ),
      );
}

/// A white card with an icon, a title and one line, that opens a page.
class HomeRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const HomeRow({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(14)),
                  child: Icon(icon, size: 22, color: AppColors.strong),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TrText(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.text)),
                      const SizedBox(height: 2),
                      TrText(subtitle, style: TextStyle(fontSize: 13, color: AppColors.textMuted, height: 1.3)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
              ],
            ),
          ),
        ),
      );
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
        const SectionTitle('Upcoming harvests', subtitle: 'From your crop calendars, next 60 days'),
        const SizedBox(height: 10),
        SizedBox(
          // Taller and wider cards for large text, so nothing is cut off.
          height: 46 + MediaQuery.textScalerOf(context).scale(76),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: harvests.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) => _buildCard(
              context,
              harvests[i],
              width: MediaQuery.textScalerOf(context).scale(170).clamp(170, 240).toDouble(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCard(BuildContext context, UpcomingHarvest h, {required double width}) {
    final underway = h.timing.phase == HarvestPhase.now || h.timing.phase == HarvestPhase.started;
    final accent = underway ? _darkGreen : Colors.orange.shade800;
    return SizedBox(
      width: width,
      child: Material(
        color: underway ? _lightGreenBg : AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => onOpen(h.listing),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: underway ? _primaryGreen.withValues(alpha: 0.5) : AppColors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CropPicture(
                      url: h.listing.imageUrl,
                      names: [h.listing.cropTypeName, h.listing.cropName, h.listing.title],
                      size: 36,
                      radius: 11,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        context.cropName(h.listing.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.text),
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
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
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
      backgroundColor: AppColors.pale(_lightGreenBg),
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
      title: TrText('Update stock: {crop}', values: {'crop': context.cropName(l.title)}, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TrText(
            'Currently ${_kg.format(l.availableStockKg)} kg available. Enter the total kg buyers can order now.',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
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
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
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
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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
        color: AppColors.surface,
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
              border: Border.all(color: noNumber ? Colors.orange.shade300 : AppColors.line),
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
                    Icon(Icons.chevron_right, color: AppColors.textMuted),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _amount('Received', summary.paidOutTotal, _green)),
                    Expanded(child: _amount('Not yet received', summary.upcomingTotal, Colors.blue.shade700)),
                  ],
                ),
                if (noNumber) ...[
                  const SizedBox(height: 10),
                  TrText(
                    // The server holds the money until there is a number.
                    summary.upcomingTotal > 0
                        ? 'Add your GCash number to receive this money.'
                        : "Add your GCash number so buyers' payments can reach you.",
                    style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.orange.shade900), fontWeight: FontWeight.w600),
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
          TrText(label, style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
          const SizedBox(height: 2),
          Text(_peso.format(value), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: color)),
        ],
      );
}
