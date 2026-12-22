import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../providers/crop_opex_controller.dart';
import '../../widgets/crop_opex_widgets.dart';
import '../../models/crop_opex.dart';
import '../../widgets/drop_section.dart';
import '../../widgets/app_header.dart';
import 'crop_info.dart';
import 'crop_opex_screen.dart';
import 'crop_opex_sheets.dart';
import 'crops_calendar_screen.dart';
import '../../localization/app_phrases.dart';
import 'farmer_orders_tab.dart' show FarmerOrdersController;

/// The CROPS tab: every crop with its stage, expense count and own OPEX
/// total. Tapping a crop opens its details, orders and expenses in place.
class CropsTab extends StatefulWidget {
  const CropsTab({
    super.key,
    required this.controller,
    required this.orders,
    required this.onAddCrop,
    required this.onOpenListing,
  });

  final CropOpexController controller;
  final FarmerOrdersController orders;

  /// Opens the crop sheet (calendar, pricing, photos).
  final OpenCropSheet onOpenListing;

  /// Starts the "add a new crop" flow (publishing a listing).
  final VoidCallback onAddCrop;

  @override
  State<CropsTab> createState() => _CropsTabState();
}

class _CropsTabState extends State<CropsTab> {
  CropOpexController get controller => widget.controller;
  VoidCallback get onAddCrop => widget.onAddCrop;

  /// Id of the open crop; opening one closes the other.
  String? _open;

  Future<void> _logExpense(BuildContext context, {String? cropId}) async {
    final saved = await showAddExpenseSheet(context, controller, cropId: cropId);
    if (!saved || !context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: TrText('Expense added.'),
        backgroundColor: FarmerThemeColors.dark,
        behavior: SnackBarBehavior.floating,
      ));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([controller, widget.orders]),
      builder: (context, _) {
        final crops = controller.crops;
        return Scaffold(
          backgroundColor: AppColors.page,
          appBar: tabAppBar(
            title: 'My Crops',
            subtitle: 'Tap a crop to see its details',
            actions: [
              OutlinedButton.icon(
                onPressed: onAddCrop,
                style: OutlinedButton.styleFrom(
                  foregroundColor: FarmerThemeColors.dark,
                  side: const BorderSide(color: FarmerThemeColors.primary),
                ),
                icon: const Icon(Icons.add, size: 18),
                label: const TrText('Crop'),
              ),
            ],
          ),
          body: RefreshIndicator(
          color: FarmerThemeColors.primary,
          onRefresh: controller.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              if (crops.isNotEmpty) ...[
                OpexTotalBanner(
                  title: 'TOTAL EXPENSES (OPEX) · ALL CROPS',
                  total: controller.totalOpex,
                  caption: controller.totalIsComplete
                      ? '${controller.totalExpenseCount} expenses across ${crops.length} crops'
                      : 'Still loading some crops…',
                  trailing: IconButton.filled(
                    tooltip: 'Log an expense',
                    style: IconButton.styleFrom(backgroundColor: AppColors.surface, foregroundColor: FarmerThemeColors.dark),
                    onPressed: () => _logExpense(context),
                    icon: const Icon(Icons.receipt_long_rounded),
                  ),
                ),
                const SizedBox(height: 18),
              ],
              if (crops.isNotEmpty) ...[
                OutlinedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => CropsCalendarScreen(controller: controller, onOpenListing: widget.onOpenListing),
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: FarmerThemeColors.dark,
                    backgroundColor: AppColors.surface,
                    side: const BorderSide(color: FarmerThemeColors.primary),
                    minimumSize: const Size(0, 46),
                  ),
                  icon: const Icon(Icons.calendar_month_outlined, size: 20),
                  label: const TrText('See all crops on one calendar', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 14),
              ],
              if (controller.error != null && crops.isNotEmpty) _errorBanner(controller.error!),
              ..._content(context, crops),
            ],
          ),
          ),
        );
      },
    );
  }

  List<Widget> _content(BuildContext context, List crops) {
    if (crops.isEmpty) {
      if (controller.error != null) {
        return [_message(Icons.cloud_off_rounded, 'Couldn\'t load your crops', controller.error!, 'Try again', controller.refresh)];
      }
      if (!controller.hasLoaded) {
        return const [
          Padding(
            padding: EdgeInsets.only(top: 60),
            child: Center(child: CircularProgressIndicator(color: FarmerThemeColors.primary)),
          ),
        ];
      }
      return [
        _message(
          Icons.eco_outlined,
          'No crops yet',
          'Add your first crop, then log what you spend on it: seeds, fertilizer, inputs, fuel and labor.',
          'Add a crop',
          onAddCrop,
        ),
      ];
    }
    return [
      for (final crop in controller.crops)
        Builder(
          key: ValueKey('crop-${crop.id}'),
          builder: (cardContext) => OpexCropCard(
          crop: crop,
          open: _open == crop.id,
          onTap: () {
            final opening = _open != crop.id;
            setState(() => _open = opening ? crop.id : null);
            if (opening) keepDropdownInView(cardContext);
          },
          details: _details(context, crop),
          onAddExpense: controller.isSaving(crop.id) ? null : () => _logExpense(context, cropId: crop.id),
          onRetry: () => controller.retryCrop(crop.id),
          ),
        ),
    ];
  }

  /// What shows under an open crop.
  Widget _details(BuildContext context, OpexCrop crop) {
    final listing = crop.listing;
    // All closed at first; the farmer opens what they need.
    return DropGroup(
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (listing != null) ...cropInfoSections(
          crop: crop,
          listing: listing,
          orders: widget.orders,
          onOpen: (section) => widget.onOpenListing(listing, section),
        ),
        DropSection(
          key: const ValueKey('Expenses'),
          icon: Icons.receipt_long_outlined,
          title: 'Expenses',
          summary: crop.expensesLoaded ? opexPeso.format(crop.totalOpex ?? 0) : 'Loading expenses…',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (crop.expenseCount > 0)
                OpexCategoryBreakdown(totals: crop.totalsByCategory)
              else
                CropDetailLine(
                  Icons.info_outline,
                  crop.expensesLoaded ? 'No expenses yet' : (crop.error ?? 'Loading expenses…'),
                ),
              OutlinedButton(
                onPressed: () => CropOpexScreen.open(
                  context,
                  controller,
                  crop.id,
                  orders: widget.orders,
                  onOpenListing: widget.onOpenListing,
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: FarmerThemeColors.dark,
                  side: const BorderSide(color: FarmerThemeColors.primary),
                ),
                child: const TrText('See or edit all expenses', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ],
      ),
    );
  }

  Widget _errorBanner(String error) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: AppColors.pale(Colors.orange.shade50), borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            Icon(Icons.info_outline, color: AppColors.ink(Colors.orange.shade800), size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: TrText('Showing your last loaded crops. $error', style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.orange.shade900))),
            ),
          ],
        ),
      );

  Widget _message(IconData icon, String title, String body, String action, VoidCallback onAction) => Padding(
        padding: const EdgeInsets.only(top: 48),
        child: Column(
          children: [
            Icon(icon, size: 56, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            TrText(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            TrText(body, textAlign: TextAlign.center, style: TextStyle(color: AppColors.ink(Colors.grey.shade700))),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: onAction,
              style: ElevatedButton.styleFrom(
                backgroundColor: FarmerThemeColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: TrText(action),
            ),
          ],
        ),
      );
}
