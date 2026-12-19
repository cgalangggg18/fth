import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../services/buyer_saved_listings.dart';
import '../../services/crop_service.dart';
import 'crop_details_screen.dart';
import 'listing_names.dart';
import 'marketplace_widgets.dart';
import '../../localization/app_phrases.dart';

/// Profile → Saved crops: the listings this buyer saved with the heart.
/// (Saved farmers are on the Farmers tab.)
class SavedCropsScreen extends StatefulWidget {
  const SavedCropsScreen({super.key});

  @override
  State<SavedCropsScreen> createState() => _SavedCropsScreenState();
}

class _SavedCropsScreenState extends State<SavedCropsScreen> {
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    if (CropService.lastMarketplaceListings.isEmpty) _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      await CropService.loadMarketplaceListings();
    } catch (_) {
      // The list below says which saved crops could not be found.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pale(BuyerColors.cream),
      appBar: AppBar(
        title: const TrText('Saved crops'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
        surfaceTintColor: AppColors.surface,
        elevation: 0,
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([SavedListings.instance, CropService.marketplaceFeedVersion]),
        builder: (context, _) {
          final ids = SavedListings.instance.ids;
          if (_loading && CropService.lastMarketplaceListings.isEmpty) {
            return const MarketplaceLoading(label: 'Loading your saved crops...');
          }
          if (ids.isEmpty) {
            return const MarketplaceMessage(
              icon: Icons.favorite_border,
              title: 'No saved crops yet',
              message: 'Tap the heart on a crop to save it here.',
            );
          }
          final feed = CropService.lastMarketplaceListings;
          final live = [for (final c in feed) if (ids.contains(c.listingId)) c];
          final missing = ids.where((id) => !live.any((c) => c.listingId == id)).toList()..sort();
          return RefreshIndicator(
            color: BuyerColors.orange,
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(12),
              children: [
                for (final crop in live) _SavedCropTile(crop: crop),
                if (missing.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 16, 4, 6),
                    child: TrText('No longer listed', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  for (final id in missing)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.remove_shopping_cart_outlined),
                        title: TrText('Listing #$id'),
                        subtitle: const TrText('Sold, removed or hidden by the farmer'),
                        trailing: IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => SavedListings.instance.toggle(id),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SavedCropTile extends StatelessWidget {
  final CropData crop;
  const _SavedCropTile({required this.crop});

  @override
  Widget build(BuildContext context) {
    final seller = [crop.farmerName, crop.farmName].whereType<String>().toSet().join(' • ');
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CropDetailsScreen(crop: crop))),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(width: 72, height: 72, child: CropPhoto(crop: crop, iconSize: 30)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TrText(crop.buyerDisplayName, style: const TextStyle(fontWeight: FontWeight.bold)),
                    if (seller.isNotEmpty)
                      TrText(seller, style: TextStyle(color: AppColors.ink(Colors.grey.shade700), fontSize: 12.5)),
                    const SizedBox(height: 4),
                    SaleStatusBadge(crop: crop, compact: true),
                    const SizedBox(height: 4),
                    TrText(
                      '₱${crop.price.toStringAsFixed(2)} / kg',
                      style: const TextStyle(color: BuyerColors.orange, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              SaveListingButton(listingId: crop.listingId, title: crop.buyerDisplayName),
            ],
          ),
        ),
      ),
    );
  }
}
