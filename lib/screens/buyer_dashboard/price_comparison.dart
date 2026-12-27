import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../localization/crop_names.dart';
import '../../providers/cart_provider.dart';
import '../../services/crop_service.dart';
import 'browse_filters.dart';
import 'listing_names.dart';
import 'marketplace_widgets.dart';

/// "Compare prices" card on a listing's details: the same crop type from
/// other farmers, cheapest first. Shows nothing when no other listing has
/// the same crop type.
class PriceComparisonSection extends StatelessWidget {
  const PriceComparisonSection({
    super.key,
    required this.crop,
    required this.listings,
    required this.onOpen,
  });

  /// The listing being viewed.
  final CropData crop;

  /// All marketplace listings (e.g. CropService.lastMarketplaceListings).
  final List<CropData> listings;

  /// Opens another listing's details.
  final void Function(CropData) onOpen;

  /// Rows shown before "Show all".
  static const int collapsedRows = 5;

  @override
  Widget build(BuildContext context) {
    final List<CropData> rows = sameTypeListings(crop, listings);
    if (rows.length < 2) return const SizedBox.shrink();
    return _ComparisonCard(crop: crop, rows: rows, onOpen: onOpen);
  }
}

/// The card itself; stateful only for the "Show all" toggle.
class _ComparisonCard extends StatefulWidget {
  const _ComparisonCard({required this.crop, required this.rows, required this.onOpen});

  final CropData crop;

  /// Same-type listings, cheapest first (at least 2).
  final List<CropData> rows;
  final void Function(CropData) onOpen;

  @override
  State<_ComparisonCard> createState() => _ComparisonCardState();
}

class _ComparisonCardState extends State<_ComparisonCard> {
  bool _showAll = false;

  bool _isCurrent(CropData other) => _sameListing(other, widget.crop);

  @override
  Widget build(BuildContext context) {
    final List<CropData> rows = widget.rows;
    final Set<String> bestIds = bestPriceListingIds(rows);
    final List<CropData> visible = _visibleRows(rows);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.pale(BuyerColors.cream),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: BuyerColors.creamBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.compare_arrows, color: BuyerColors.orange, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Compare prices',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            comparisonSummary(context.cropName(widget.crop.buyerTitle), rows),
            style: TextStyle(color: AppColors.ink(Colors.grey.shade800), fontSize: 13, height: 1.3),
          ),
          const SizedBox(height: 12),
          for (final CropData row in visible)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _ComparisonRow(
                crop: row,
                isCurrent: _isCurrent(row),
                isBest: bestIds.contains(row.listingId),
                onTap: _isCurrent(row) ? null : () => widget.onOpen(row),
              ),
            ),
          if (rows.length > PriceComparisonSection.collapsedRows)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _showAll = !_showAll),
                style: TextButton.styleFrom(foregroundColor: BuyerColors.orange),
                icon: Icon(_showAll ? Icons.expand_less : Icons.expand_more),
                label: Text(_showAll ? 'Show fewer' : 'Show all ${rows.length}'),
              ),
            ),
        ],
      ),
    );
  }

  /// The cheapest rows, keeping the current listing visible: when it is not
  /// among the cheapest, it takes the last place.
  List<CropData> _visibleRows(List<CropData> rows) {
    const int limit = PriceComparisonSection.collapsedRows;
    if (_showAll || rows.length <= limit) return rows;
    final List<CropData> top = rows.take(limit).toList();
    if (!top.any(_isCurrent)) {
      final int index = rows.indexWhere(_isCurrent);
      if (index >= 0) top[limit - 1] = rows[index];
    }
    return top;
  }
}

/// Listings with the same crop type as [crop] (by buyerTitle, ignoring
/// case), cheapest first. [crop] takes the place of its own listing's entry,
/// so its row shows the same price as the rest of the page, and is included
/// even when [listings] does not have it. Listings with no price (0) go last.
List<CropData> sameTypeListings(CropData crop, List<CropData> listings) {
  final String type = crop.buyerTitle.toLowerCase();
  final List<CropData> same = <CropData>[
    for (final CropData other in listings)
      if (_sameListing(other, crop))
        crop
      else if (other.buyerTitle.toLowerCase() == type)
        other,
  ];
  if (!same.any((CropData other) => identical(other, crop))) same.add(crop);

  // Sort by price; ties keep the marketplace order (Dart's sort is not stable).
  final Map<CropData, int> order = <CropData, int>{
    for (int i = 0; i < same.length; i++) same[i]: i,
  };
  double sortPrice(CropData c) => c.price > 0 ? c.price : double.infinity;
  same.sort((CropData a, CropData b) {
    final int byPrice = sortPrice(a).compareTo(sortPrice(b));
    return byPrice != 0 ? byPrice : order[a]!.compareTo(order[b]!);
  });
  return same;
}

/// "Onion from 3 farmers: ₱45.00–₱60.00/kg", or "4 Onion listings from
/// 3 farmers: ..." when a farmer has more than one listing.
String comparisonSummary(String title, List<CropData> rows) {
  // Count farmers by id when known; otherwise each listing counts as one.
  final Set<String> farmers = <String>{
    for (final CropData row in rows) row.farmerId ?? 'listing:${row.listingId ?? row.id}',
  };
  final int farmerCount = farmers.length;
  final String farmerWord = farmerCount == 1 ? 'farmer' : 'farmers';
  final String who = farmerCount == rows.length
      ? '$title from $farmerCount $farmerWord'
      : '${rows.length} $title listings from $farmerCount $farmerWord';

  final List<double> prices =
      rows.map((CropData row) => row.price).where((double price) => price > 0).toList();
  if (prices.isEmpty) return who;
  prices.sort();
  final double low = prices.first;
  final double high = prices.last;
  final String range = (high - low).abs() < 0.005
      ? BuyerFormat.pricePerKg(low)
      : '${BuyerFormat.peso(low)}–${BuyerFormat.pricePerKg(high)}';
  return '$who: $range';
}

/// Same listing: by listing id when both have one, else the same object/id.
bool _sameListing(CropData a, CropData b) {
  if (identical(a, b)) return true;
  if (a.listingId != null && b.listingId != null) return a.listingId == b.listingId;
  return a.id == b.id;
}

class _ComparisonRow extends StatelessWidget {
  const _ComparisonRow({
    required this.crop,
    required this.isCurrent,
    required this.isBest,
    required this.onTap,
  });

  final CropData crop;
  final bool isCurrent;
  final bool isBest;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final String seller =
        crop.farmerName ?? crop.farmName ?? (crop.farmerVerified ? 'Verified farmer' : 'Farmer');
    final String? description = crop.buyerDescription;
    final String? unavailable = CartProvider.unavailableLabel(crop);
    final String stock = unavailable ?? BuyerFormat.stock(crop.availableKg, preorder: crop.isPreorder);
    final String price = crop.price > 0 ? BuyerFormat.pricePerKg(crop.price) : 'Price not set';

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isCurrent ? BuyerColors.orange : BuyerColors.creamBorder,
              width: isCurrent ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FarmerAvatar(photoUrl: crop.farmerPhotoUrl, name: crop.farmerName, size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            seller,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ),
                        if (crop.farmerVerified) ...[
                          const SizedBox(width: 4),
                          const VerifiedBadge(compact: true),
                        ],
                      ],
                    ),
                    if (description != null)
                      Text(
                        description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: AppColors.ink(Colors.grey.shade700), fontSize: 12.5),
                      ),
                    const SizedBox(height: 4),
                    // Wrap, so price, stock and badges move to a new line
                    // instead of overflowing at large text sizes.
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          price,
                          style: const TextStyle(
                            color: BuyerColors.orange,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          stock,
                          style: TextStyle(
                            color: unavailable != null ? Colors.red[700] : AppColors.ink(Colors.grey.shade700),
                            fontSize: 12,
                          ),
                        ),
                        // On sale or Pre-order, so buyers compare like with like.
                        SaleStatusBadge(crop: crop, compact: true),
                        if (isBest) const BestPriceBadge(),
                        if (isCurrent) const _ThisListingBadge(),
                      ],
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Padding(
                  padding: const EdgeInsets.only(left: 4, top: 8),
                  child: Icon(Icons.chevron_right, color: Colors.grey[500]),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Orange outline pill marking the listing being viewed.
class _ThisListingBadge extends StatelessWidget {
  const _ThisListingBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.pale(BuyerColors.cream),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: BuyerColors.orange),
      ),
      child: const Text(
        'This listing',
        style: TextStyle(color: BuyerColors.orange, fontSize: 12, fontWeight: FontWeight.bold),
      ),
    );
  }
}
