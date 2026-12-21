import 'package:flutter/material.dart';
import '../ratings/rate_orders_screen.dart' show RatingSummaryLine;
import '../../widgets/freshness_chip.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../utils/stable_network_image.dart';
import 'package:provider/provider.dart';
import '../../models/buyer_marketplace_models.dart' show StagePhoto;
import '../../providers/cart_provider.dart';
import '../../services/crop_service.dart';
import '../../utils/crop_status.dart';
import '../../utils/delivery_estimate.dart';
import 'add_to_cart_sheet.dart';
import 'buyer_farmer_profile_screen.dart';
import '../../services/buyer_saved_listings.dart';
import 'buyer_blocked_farmers.dart';
import 'buyer_messages.dart';
import 'cart_screen.dart';
import 'harvest_alerts.dart';
import 'listing_names.dart';
import 'marketplace_widgets.dart';
import 'price_comparison.dart';
import '../../localization/app_phrases.dart';

class CropDetailsScreen extends StatelessWidget {
  final CropData crop;

  /// Opened from the farmer's profile: tapping the farmer card goes back to
  /// it instead of stacking another profile on top.
  final bool openedFromFarmerProfile;

  const CropDetailsScreen({super.key, required this.crop, this.openedFromFarmerProfile = false});

  void _openFarmer(BuildContext context, CropData crop) {
    final id = crop.farmerId;
    if (id == null) return;
    if (openedFromFarmerProfile) {
      Navigator.pop(context);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => BuyerFarmerProfileScreen(farmerId: id, seed: crop)),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Builds again whenever the listings are reloaded (e.g. after an order
    // changed the stock), so the page never shows an old price or stock.
    return ValueListenableBuilder<int>(
      valueListenable: CropService.marketplaceFeedVersion,
      builder: (context, _, _) => _buildPage(context),
    );
  }

  Widget _buildPage(BuildContext context) {
    // The opening screen's copy can be older than the feed (another screen
    // may have reloaded it since). Use the newest one, so the header, the
    // order bar and "Compare prices" show the same price and stock.
    final crop = newestListingCopy(this.crop);
    final status = CropStatusResolver.of(crop);
    final isPreOrder = SaleStatusResolver.of(crop) == SaleStatus.preOrder;
    final cart = context.watch<CartProvider>();
    final inCartKg = cart.quantityFor(crop.listingId);
    final pickedDate = cart.itemFor(crop.listingId)?.deliveryDate;
    final unavailable = CartProvider.unavailableLabel(crop);
    // Listings of the same crop type, for "Compare prices".
    final sameType = sameTypeListings(crop, CropService.lastMarketplaceListings);

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 290,
            pinned: true,
            backgroundColor: AppColors.surface,
            foregroundColor: AppColors.text,
            surfaceTintColor: AppColors.surface,
            leading: const Padding(padding: EdgeInsets.all(6), child: _RoundBackButton()),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: SaveListingButton(listingId: crop.listingId, title: crop.buyerDisplayName, onPhoto: true),
              ),
              FarmerSafetyMenu(
                farmerId: crop.farmerId,
                farmerName: crop.farmerName,
                iconColor: Colors.white,
                onBlocked: () => Navigator.of(context).maybePop(),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _CircleAction(
                  tooltip: 'Cart',
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CartScreen())),
                  child: Badge(
                    isLabelVisible: cart.itemCount > 0,
                    label: TrText('${cart.itemCount}'),
                    backgroundColor: BuyerColors.orange,
                    child: const Icon(Icons.shopping_cart_outlined, size: 22),
                  ),
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  CropPhoto(crop: crop, iconSize: 96),
                  // Soft fade so the badges stay readable on any photo.
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.0, 0.25, 0.7, 1.0],
                        colors: [Color(0x33000000), Colors.transparent, Colors.transparent, Color(0x66000000)],
                      ),
                    ),
                  ),
                  // "On sale" / "Pre-order" sits above the name (_Header).
                  // Stock problems already replace the "On sale" badge (Out of Stock).
                  if (unavailable != null && !SaleStatusBadge.hidesSaleStatus(crop))
                    Positioned(right: 16, bottom: 32, child: UnavailableBadge(label: unavailable)),
                  // Rounded top of the white sheet below, over the photo.
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: -1,
                    child: Container(
                      height: 20,
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Header(crop: crop, status: status, inCartKg: inCartKg),
                    const SizedBox(height: 18),
                    _FarmerCard(crop: crop, onTap: crop.farmerId == null ? null : () => _openFarmer(context, crop)),
                    const SizedBox(height: 16),
                    _ProductCard(crop: crop, inCartKg: inCartKg, unavailable: unavailable),
                    // Nothing to deliver when it can't be ordered.
                    if (unavailable == null) ...[
                      if (isPreOrder) ...[
                        const SizedBox(height: 16),
                        _PreOrderNote(crop: crop),
                      ],
                      const SizedBox(height: 16),
                      _DeliveryCard(crop: crop, pickedDate: pickedDate),
                    ],
                    // The section hides itself with fewer than 2 listings;
                    // this check just avoids an empty gap.
                    if (sameType.length >= 2) ...[
                      const SizedBox(height: 16),
                      PriceComparisonSection(
                        crop: crop,
                        listings: CropService.lastMarketplaceListings,
                        onOpen: (other) =>
                            Navigator.push(context, MaterialPageRoute(builder: (_) => CropDetailsScreen(crop: other))),
                      ),
                    ],
                    const SizedBox(height: 16),
                    _CalendarCard(crop: crop, status: status),
                    // The button hides itself too; this check avoids an empty gap.
                    if (HarvestAlerts.canWatch(crop)) ...[
                      const SizedBox(height: 10),
                      SizedBox(width: double.infinity, child: NotifyWhenReadyButton(crop: crop)),
                    ],
                    if (crop.stagePhotos.any((p) => p.hasPhoto)) ...[
                      const SizedBox(height: 16),
                      _GrowthPhotos(photos: crop.stagePhotos),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _OrderBar(crop: crop, isPreOrder: isPreOrder, inCartKg: inCartKg, unavailable: unavailable),
    );
  }
}

// ---------------------------------------------------------------------------
// Header: name, price and quick facts
// ---------------------------------------------------------------------------

class _Header extends StatelessWidget {
  final CropData crop;
  final CropStatus status;
  final double inCartKg;
  const _Header({required this.crop, required this.status, required this.inCartKg});

  @override
  Widget build(BuildContext context) {
    final description = crop.buyerDescription;
    final days = CropStatusResolver.daysToHarvest(crop);

    final String stockText;
    if (!crop.hasAvailableKg) {
      stockText = 'Stock not set';
    } else if (crop.availableKg <= 0) {
      stockText = 'Sold out';
    } else {
      stockText = BuyerFormat.stock(crop.availableKg, preorder: crop.isPreorder);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // "On sale" or "Pre-order · Harvest Jan 10" (shrinks at large text).
        SaleStatusBadge(crop: crop),
        // "Good until Thu, Dec 24 · estimate" and the Farmer's ratings.
        if (crop.freshness != null) ...[
          const SizedBox(height: 6),
          FreshnessChip(freshness: crop.freshness),
        ],
        if (crop.isPreorder && crop.regionalSeason != null) ...[
          const SizedBox(height: 6),
          Text(
            '${context.tr(crop.regionalSeason!)} ${context.tr('A typical season, not a guarantee of the harvest.')}',
            style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
        ],
        const SizedBox(height: 6),
        RatingSummaryLine(summary: crop.farmerRating, who: 'Farmer rating'),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Crop type as the title ("Onion"), the farmer's listing
                  // title as the description ("White").
                  TrText(crop.buyerTitle, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, height: 1.15)),
                  if (description != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: 'Description: ', style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 13)),
                            TextSpan(
                              text: description,
                              style: TextStyle(color: AppColors.text, fontSize: 14, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // At most 40% of the screen width; with very large text the
            // price shrinks instead of overflowing.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topRight,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    TrText(
                      BuyerFormat.peso(crop.price),
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: BuyerColors.orange),
                    ),
                    TrText('per kg', style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12.5)),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _FactChip(
              icon: Icons.inventory_2_outlined,
              text: stockText,
              color: (crop.hasAvailableKg && crop.availableKg > 0) ? null : Colors.red[700],
            ),
            // Show the harvest date clearly at the top of the crop page.
            if (crop.hasHarvestDate) ...[
              _FactChip(
                icon: Icons.event_outlined,
                text: crop.harvestEndDate != null
                    ? 'Harvest ${BuyerFormat.shortDate(crop.harvestDate)} – ${BuyerFormat.date(crop.harvestEndDate!)}'
                    : 'Harvest ${BuyerFormat.date(crop.harvestDate)}',
                color: status == CropStatus.ready ? BuyerColors.verified : SaleStatusBadge.preOrderText,
              ),
              if (days != null && days > 0 && status != CropStatus.ready)
                _FactChip(
                  icon: Icons.hourglass_bottom,
                  text: 'Harvest ${BuyerFormat.relativeDays(days)}',
                  color: SaleStatusBadge.preOrderText,
                ),
            ] else
              _FactChip(
                icon: Icons.event_busy_outlined,
                text: 'Harvest date not set',
                color: Colors.red[700],
              ),
            if (inCartKg > 0)
              _FactChip(
                icon: Icons.shopping_cart_outlined,
                text: '${BuyerFormat.kg(inCartKg)} in cart',
                color: BuyerColors.orange,
              ),
          ],
        ),
      ],
    );
  }
}

class _FactChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color? color;
  const _FactChip({required this.icon, required this.text, this.color});

  @override
  Widget build(BuildContext context) {
    final fg = color ?? Colors.grey[800]!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color == null ? const Color(0xFFF3F4F6) : fg.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          // Flexible: with very large text the chip wraps instead of overflowing.
          Flexible(child: TrText(text, style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Farmer card (tappable)
// ---------------------------------------------------------------------------

class _FarmerCard extends StatelessWidget {
  final CropData crop;
  final VoidCallback? onTap;
  const _FarmerCard({required this.crop, this.onTap});

  @override
  Widget build(BuildContext context) {
    final verified = crop.farmerVerified;
    final name = crop.farmerName ?? crop.farmName ?? (verified ? 'Verified farmer' : 'Farmer');
    // Show the farm name on its own line only when the title is the person.
    final farmLine = (crop.farmerName != null && crop.farmName != null) ? crop.farmName : null;

    return Material(
      color: AppColors.pale(BuyerColors.cream),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: BuyerColors.creamBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TrText(
                'SOLD BY',
                style: TextStyle(color: Colors.brown[400], fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.8),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  FarmerAvatar(photoUrl: crop.farmerPhotoUrl, name: crop.farmerName, size: 52),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: TrText(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold),
                              ),
                            ),
                            if (verified) ...[const SizedBox(width: 6), const VerifiedBadge(compact: true)],
                          ],
                        ),
                        if (farmLine != null) ...[
                          const SizedBox(height: 2),
                          _IconText(icon: Icons.agriculture_outlined, text: farmLine),
                        ],
                        const SizedBox(height: 2),
                        _IconText(
                          icon: Icons.place_outlined,
                          text: crop.farmLocation ?? 'Location not shared yet',
                          muted: crop.farmLocation == null,
                        ),
                      ],
                    ),
                  ),
                  if (onTap != null) const Icon(Icons.chevron_right, color: BuyerColors.orange, size: 28),
                ],
              ),
              const SizedBox(height: 10),
              const Divider(height: 1, color: BuyerColors.creamBorder),
              const SizedBox(height: 10),
              if (onTap != null)
                const Row(
                  children: [
                    Icon(Icons.storefront_outlined, size: 18, color: BuyerColors.orange),
                    SizedBox(width: 6),
                    Expanded(
                      child: TrText(
                        'View farmer profile & other crops',
                        style: TextStyle(color: BuyerColors.orange, fontWeight: FontWeight.bold, fontSize: 13.5),
                      ),
                    ),
                    Icon(Icons.arrow_forward, size: 18, color: BuyerColors.orange),
                    SizedBox(width: 4),
                  ],
                )
              else
                TrText(
                  "This farmer's profile isn't available for this listing yet.",
                  style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12.5),
                ),
              // Taps here open the chat, not the profile behind the card.
              if (crop.farmerId != null) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: MessageFarmerButton(farmerId: crop.farmerId!, farmerName: crop.farmerName),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _IconText extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool muted;
  const _IconText({required this.icon, required this.text, this.muted = false});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 15, color: AppColors.ink(Colors.grey.shade600)),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: TrText(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              color: muted ? Colors.grey[500] : AppColors.ink(Colors.grey.shade800),
              fontStyle: muted ? FontStyle.italic : FontStyle.normal,
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Crop calendar
// ---------------------------------------------------------------------------

class _CalendarCard extends StatelessWidget {
  final CropData crop;
  final CropStatus status;
  const _CalendarCard({required this.crop, required this.status});

  /// Which of the 4 steps the crop is on: 0 land prep, 1 planting,
  /// 2 growing, 3 harvest. -1 when unknown.
  int _currentStep() {
    final stage = crop.growthStage.toLowerCase();
    if (stage.contains('harvest') || stage.contains('packing') || stage.contains('ready')) return 3;
    if (stage.contains('grow')) return 2;
    if (stage.contains('plant')) return 1;
    if (stage.contains('land') || stage.contains('prep')) return 0;

    final today = DateUtils.dateOnly(DateTime.now());
    if (crop.hasHarvestDate && !crop.harvestDate.isAfter(today)) return 3;
    if (crop.hasPlantingDate && !crop.plantingDate.isAfter(today)) return 2;
    if (crop.hasPlantingDate || crop.landPreparationDate != null) return 0;

    switch (status) {
      case CropStatus.upcoming:
        return 0;
      case CropStatus.growing:
        return 2;
      case CropStatus.ready:
        return 3;
      case CropStatus.unscheduled:
        return -1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasDates = crop.hasPlantingDate || crop.hasHarvestDate || crop.landPreparationDate != null;
    final hasStage = crop.growthStage.trim().isNotEmpty;

    return _Card(
      title: 'Crop calendar',
      icon: Icons.event_note_outlined,
      // Same "On sale" / "Pre-order" words as the badge above the name.
      trailing: SaleStatusBadge(crop: crop, compact: true),
      child: (!hasDates && !hasStage) ? _emptyCalendar() : _timeline(hasDates),
    );
  }

  Widget _emptyCalendar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: AppColors.pale(BuyerColors.cream), shape: BoxShape.circle),
            child: const Icon(Icons.calendar_month_outlined, color: BuyerColors.orange, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TrText('No schedule shared yet', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 2),
                TrText(
                  "The farmer hasn't posted a harvest date for this crop yet. Ordering opens once a harvest date is set.",
                  style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12.5, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _timeline(bool hasDates) {
    final current = _currentStep();
    final days = CropStatusResolver.daysToHarvest(crop);

    String? harvestText;
    if (crop.hasHarvestDate) {
      harvestText = BuyerFormat.date(crop.harvestDate);
      final end = crop.harvestEndDate;
      if (end != null) harvestText = '${BuyerFormat.shortDate(crop.harvestDate)} – ${BuyerFormat.date(end)}';
      if (crop.harvestPeriod.trim().isNotEmpty) harvestText = '$harvestText (${crop.harvestPeriod.trim()})';
    }

    String? growingText;
    if (current == 2 && crop.growthStageUpdatedOn != null) {
      growingText = 'Last update ${BuyerFormat.date(crop.growthStageUpdatedOn!)}';
    } else if (crop.hasPlantingDate && crop.hasHarvestDate) {
      final weeks = (crop.harvestDate.difference(crop.plantingDate).inDays / 7).round();
      if (weeks > 0) growingText = 'About $weeks weeks';
    }

    final steps = <_Step>[
      _Step('Land preparation', Icons.landscape_outlined,
          crop.landPreparationDate == null ? null : BuyerFormat.date(crop.landPreparationDate!)),
      _Step('Planting', Icons.grass, crop.hasPlantingDate ? BuyerFormat.date(crop.plantingDate) : null),
      _Step('Growing', Icons.spa_outlined, growingText),
      _Step('Harvest', Icons.agriculture, harvestText),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (days != null) _countdown(days),
        for (var i = 0; i < steps.length; i++)
          _TimelineRow(
            step: steps[i],
            state: current < 0
                ? _StepState.future
                : (i < current ? _StepState.done : (i == current ? _StepState.current : _StepState.future)),
            color: BuyerColors.orange,
            isLast: i == steps.length - 1,
          ),
        if (crop.growthStage.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          _IconText(
            icon: Icons.photo_camera_outlined,
            text: 'Farmer update: ${crop.growthStage.trim()}'
                '${crop.growthStageUpdatedOn == null ? '' : ' • ${BuyerFormat.date(crop.growthStageUpdatedOn!)}'}',
          ),
        ],
        if (!hasDates) ...[
          const SizedBox(height: 6),
          TrText(
            "The farmer hasn't posted calendar dates yet.",
            style: TextStyle(color: Colors.grey[500], fontSize: 12, fontStyle: FontStyle.italic),
          ),
        ],
      ],
    );
  }

  Widget _countdown(int days) {
    final ready = status == CropStatus.ready;
    final String title;
    if (ready && days > 0) {
      // The farmer's "Harvesting" update came before the planned date.
      title = 'Harvest started early (farmer update)';
    } else if (ready) {
      title = days == 0 ? 'Harvest starts today' : 'Harvest started ${BuyerFormat.relativeDays(days)}';
    } else {
      title = 'Harvest ${BuyerFormat.relativeDays(days)}';
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: AppColors.pale(BuyerColors.cream), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Icon(ready ? Icons.check_circle : Icons.hourglass_bottom, color: BuyerColors.orange, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: TrText(title, style: const TextStyle(color: SaleStatusBadge.preOrderText, fontWeight: FontWeight.bold)),
          ),
          if (!ready && days > 0)
            TrText(
              days == 1 ? '1 day' : '$days days',
              style: const TextStyle(color: SaleStatusBadge.preOrderText, fontWeight: FontWeight.w600, fontSize: 12.5),
            ),
        ],
      ),
    );
  }
}

class _Step {
  final String label;
  final IconData icon;
  final String? detail;
  const _Step(this.label, this.icon, this.detail);
}

enum _StepState { done, current, future }

class _TimelineRow extends StatelessWidget {
  final _Step step;
  final _StepState state;
  final Color color;
  final bool isLast;
  const _TimelineRow({required this.step, required this.state, required this.color, required this.isLast});

  @override
  Widget build(BuildContext context) {
    final active = state != _StepState.future;
    final dotColor = active ? color : Colors.grey[350]!;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 32,
            child: Column(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: state == _StepState.future ? Colors.white : (state == _StepState.current ? color : color.withValues(alpha: 0.15)),
                    border: Border.all(color: dotColor, width: 2),
                  ),
                  child: Icon(
                    state == _StepState.done ? Icons.check : step.icon,
                    size: 15,
                    color: state == _StepState.current ? Colors.white : dotColor,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      color: state == _StepState.done ? color.withValues(alpha: 0.5) : Colors.grey[300],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: 4, bottom: isLast ? 4 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      // Flexible: a long label wraps when the text is very large.
                      Flexible(
                        child: TrText(
                          step.label,
                          style: TextStyle(
                            fontWeight: state == _StepState.current ? FontWeight.bold : FontWeight.w600,
                            color: active ? AppColors.text : AppColors.ink(Colors.grey.shade600),
                          ),
                        ),
                      ),
                      if (state == _StepState.current) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                          child: TrText('NOW', style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  TrText(
                    step.detail ?? 'Date not shared',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: step.detail == null ? Colors.grey[400] : AppColors.ink(Colors.grey.shade700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Growth photos
// ---------------------------------------------------------------------------

class _GrowthPhotos extends StatelessWidget {
  final List<StagePhoto> photos;
  const _GrowthPhotos({required this.photos});

  @override
  Widget build(BuildContext context) {
    // Newest first.
    final shown = photos.where((p) => p.hasPhoto).toList().reversed.toList();
    // Photo + gap + two caption lines, grown with the phone's font size.
    final scaler = MediaQuery.textScalerOf(context);
    final stripHeight = 100 + 6 + scaler.scale(13) * 1.5 + scaler.scale(12) * 1.5 + 4;
    return _Card(
      title: 'Growth updates',
      icon: Icons.photo_library_outlined,
      trailing: TrText('${shown.length}', style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontWeight: FontWeight.w600)),
      child: SizedBox(
        height: stripHeight,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: shown.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (context, i) {
            final p = shown[i];
            final taken = DateTime.tryParse(p.takenOn ?? '');
            return GestureDetector(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => _PhotoViewer(photos: shown, initial: i)),
              ),
              child: SizedBox(
                width: 130,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 130,
                        height: 100,
                        child: Image(
                          image: StableNetworkImage(p.photoUrl!),
                          fit: BoxFit.cover,
                          loadingBuilder: (context, child, progress) =>
                              progress == null ? child : Container(color: AppColors.pale(Colors.grey.shade100)),
                          errorBuilder: (context, error, stackTrace) => Container(
                            color: AppColors.pale(Colors.grey.shade100),
                            child: Icon(Icons.broken_image_outlined, color: Colors.grey[400]),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TrText(p.stageLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    if (taken != null)
                      TrText(BuyerFormat.date(taken), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12)),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PhotoViewer extends StatefulWidget {
  final List<StagePhoto> photos;
  final int initial;
  const _PhotoViewer({required this.photos, required this.initial});

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late int _index = widget.initial;
  late final PageController _controller = PageController(initialPage: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.photos[_index];
    final taken = DateTime.tryParse(p.takenOn ?? '');
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: TrText('${_index + 1} of ${widget.photos.length}', style: const TextStyle(fontSize: 16)),
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _controller,
              itemCount: widget.photos.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (context, i) => InteractiveViewer(
                child: Center(
                  child: Image(
                    image: StableNetworkImage(widget.photos[i].photoUrl!),
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) =>
                        const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 64),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TrText(
                    taken == null ? p.stageLabel : '${p.stageLabel} • ${BuyerFormat.date(taken)}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  if (p.caption != null) ...[
                    const SizedBox(height: 4),
                    TrText(p.caption!, style: const TextStyle(color: Colors.white70)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Product details and notes
// ---------------------------------------------------------------------------

class _ProductCard extends StatelessWidget {
  final CropData crop;
  final double inCartKg;
  final String? unavailable;
  const _ProductCard({required this.crop, required this.inCartKg, required this.unavailable});

  @override
  Widget build(BuildContext context) {
    final String availableText;
    if (!crop.hasAvailableKg) {
      availableText = 'Not set';
    } else if (crop.availableKg <= 0) {
      availableText = 'Sold out';
    } else {
      availableText = BuyerFormat.kg(crop.availableKg);
    }

    return _Card(
      title: 'Product details',
      icon: Icons.info_outline,
      child: Column(
        children: [
          _DetailRow(
            icon: Icons.inventory_2_outlined,
            label: 'Available now',
            value: availableText,
            valueColor: unavailable != null ? Colors.red[700] : null,
          ),
          _DetailRow(icon: Icons.sell_outlined, label: 'Price', value: BuyerFormat.pricePerKg(crop.price)),
          if (crop.expectedQuantityKg != null && crop.expectedQuantityKg! > 0)
            _DetailRow(
              icon: Icons.agriculture_outlined,
              label: 'Expected harvest',
              value: BuyerFormat.kg(crop.expectedQuantityKg!),
            ),
          if (crop.batchNumber.isNotEmpty)
            _DetailRow(icon: Icons.qr_code_2, label: 'Batch number', value: crop.batchNumber),
          if (inCartKg > 0)
            _DetailRow(
              icon: Icons.shopping_cart_outlined,
              label: 'In your cart',
              value: BuyerFormat.kg(inCartKg),
              valueColor: BuyerColors.orange,
            ),
        ],
      ),
    );
  }
}

/// Shown for pre-order crops: what ordering before the harvest means.
class _PreOrderNote extends StatelessWidget {
  final CropData crop;
  const _PreOrderNote({required this.crop});

  @override
  Widget build(BuildContext context) {
    final harvest = harvestStartOf(crop);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.pale(BuyerColors.cream), borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lightbulb_outline, color: BuyerColors.orange, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: TrText(
              harvest != null
                  ? 'Pre-order: this crop is still growing. Ordering now reserves part of the harvest '
                      'starting ${BuyerFormat.date(harvest)}, and delivery comes after that.'
                  : 'Pre-order: this crop is still growing and the farmer hasn\'t set a harvest date yet. '
                      'Ordering now reserves part of the coming harvest.',
              style: TextStyle(color: Colors.brown[700], fontSize: 12.5, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Estimated delivery": the date picked in the cart, or a window after
/// the harvest (or after ordering), and why earlier dates can't be picked.
class _DeliveryCard extends StatelessWidget {
  final CropData crop;

  /// The delivery date already picked for this crop in the cart.
  final DateTime? pickedDate;
  const _DeliveryCard({required this.crop, this.pickedDate});

  @override
  Widget build(BuildContext context) {
    final estimate = estimateForCrop(crop, chosenDate: pickedDate);
    final earliest = earliestDeliveryDate(crop);
    final latest = latestDeliveryDate(crop);
    final limitedByHarvest = earliest.isAfter(serverToday());

    final String hint;
    if (pickedDate != null && isOutsideDeliveryWindow(crop, pickedDate!)) {
      // The date passed, or falls outside the harvest/estimated window.
      hint = 'This date is outside the harvest window. Pick between ${BuyerFormat.date(earliest)} and ${BuyerFormat.date(latest)} in your cart.';
    } else if (pickedDate != null) {
      hint = 'You can change it in your cart (${BuyerFormat.shortDate(earliest)} – ${BuyerFormat.date(latest)}).';
    } else if (limitedByHarvest) {
      hint = 'You can pick a date in the cart from ${BuyerFormat.date(earliest)} to ${BuyerFormat.date(latest)}.';
    } else {
      hint = 'You can pick a delivery date in the cart (${BuyerFormat.shortDate(earliest)} – ${BuyerFormat.date(latest)}).';
    }

    return _Card(
      title: 'Estimated delivery',
      icon: Icons.local_shipping_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TrText(
            estimate?.label ?? 'After the harvest',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.text),
          ),
          const SizedBox(height: 4),
          TrText(
            estimate?.basis ?? 'The farmer hasn\'t set a harvest date yet, so we can\'t estimate the delivery date.',
            style: TextStyle(color: AppColors.ink(Colors.grey.shade700), fontSize: 12.5, height: 1.35),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.event_available_outlined, size: 16, color: BuyerColors.orange),
              const SizedBox(width: 6),
              Expanded(child: TrText(hint, style: TextStyle(color: AppColors.ink(Colors.grey.shade800), fontSize: 12.5))),
            ],
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget? trailing;
  final Widget child;
  const _Card({required this.title, required this.icon, required this.child, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEDEEF0)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 19, color: BuyerColors.orange),
              const SizedBox(width: 8),
              // Wrap: with very large text the trailing badge moves under
              // the title instead of overflowing.
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    TrText(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    if (trailing != null) FittedBox(fit: BoxFit.scaleDown, child: trailing),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;
  const _DetailRow({required this.icon, required this.label, required this.value, this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Colors.grey[500]),
          const SizedBox(width: 10),
          Expanded(child: TrText(label, style: TextStyle(color: AppColors.ink(Colors.grey.shade700)))),
          const SizedBox(width: 12),
          Flexible(
            child: TrText(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(fontWeight: FontWeight.w600, color: valueColor ?? AppColors.text),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bottom order bar (same behaviour as before)
// ---------------------------------------------------------------------------

class _OrderBar extends StatelessWidget {
  final CropData crop;

  /// Still growing: the button says PRE-ORDER instead of ADD TO CART.
  final bool isPreOrder;
  final double inCartKg;
  final String? unavailable;
  const _OrderBar({required this.crop, required this.isPreOrder, required this.inCartKg, required this.unavailable});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, -2))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (unavailable != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TrText(
                  CartProvider.unavailableReason(crop) ?? unavailable!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.red[700], fontSize: 12.5),
                ),
              ),
            ElevatedButton(
              onPressed: unavailable != null ? null : () => showAddToCartSheet(context, crop),
              style: ElevatedButton.styleFrom(
                backgroundColor: BuyerColors.orange,
                disabledBackgroundColor: Colors.grey[300],
                elevation: 0,
                minimumSize: const Size(double.infinity, 52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: TrText(
                unavailable != null
                    ? unavailable!.toUpperCase()
                    : (inCartKg > 0
                        ? 'IN CART: ${BuyerFormat.kg(inCartKg)} • CHANGE'
                        : (isPreOrder ? 'PRE-ORDER' : 'ADD TO CART')),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: unavailable != null ? Colors.grey[600] : Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// App bar buttons that stay visible on top of the photo
// ---------------------------------------------------------------------------

class _RoundBackButton extends StatelessWidget {
  const _RoundBackButton();

  @override
  Widget build(BuildContext context) {
    return _CircleAction(
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: () => Navigator.maybePop(context),
      child: const Icon(Icons.arrow_back, size: 22),
    );
  }
}

class _CircleAction extends StatelessWidget {
  final String tooltip;
  final VoidCallback onPressed;
  final Widget child;
  const _CircleAction({required this.tooltip, required this.onPressed, required this.child});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.92),
      shape: const CircleBorder(),
      elevation: 1,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: child,
        color: AppColors.text,
      ),
    );
  }
}
