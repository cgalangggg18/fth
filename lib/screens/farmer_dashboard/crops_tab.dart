import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../providers/crop_opex_controller.dart';
import '../../widgets/crop_opex_widgets.dart';
import 'crop_opex_screen.dart';
import 'crop_opex_sheets.dart';
import '../../localization/app_phrases.dart';

/// The CROPS tab: every crop with its stage, expense count and own OPEX total.
class CropsTab extends StatelessWidget {
  const CropsTab({super.key, required this.controller, required this.onAddCrop});

  final CropOpexController controller;

  /// Starts the "add a new crop" flow (publishing a listing).
  final VoidCallback onAddCrop;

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
      animation: controller,
      builder: (context, _) {
        final crops = controller.crops;
        return RefreshIndicator(
          color: FarmerThemeColors.primary,
          onRefresh: controller.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TrText('My Crops', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                        SizedBox(height: 2),
                        TrText('Operating expenses per crop', style: TextStyle(color: Colors.grey)),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: onAddCrop,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: FarmerThemeColors.dark,
                      side: const BorderSide(color: FarmerThemeColors.primary),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    ),
                    icon: const Icon(Icons.add, size: 18),
                    label: const TrText('Crop'),
                  ),
                ],
              ),
              const SizedBox(height: 18),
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
              if (controller.error != null && crops.isNotEmpty) _errorBanner(controller.error!),
              ..._content(context, crops),
            ],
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
        OpexCropCard(
          crop: crop,
          onTap: () => CropOpexScreen.open(context, controller, crop.id),
          onAddExpense: controller.isSaving(crop.id) ? null : () => _logExpense(context, cropId: crop.id),
          onRetry: () => controller.retryCrop(crop.id),
        ),
    ];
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
