import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../utils/stable_network_image.dart';
import 'package:provider/provider.dart';
import '../../models/buyer_farmer_profile.dart';
import '../../providers/cart_provider.dart';
import '../../services/buyer_farmer_service.dart';
import '../../services/buyer_saved_farmers.dart';
import '../../services/crop_service.dart';
import '../../utils/crop_status.dart';
import 'add_to_cart_sheet.dart';
import 'buyer_blocked_farmers.dart';
import 'buyer_messages.dart';
import 'cart_screen.dart';
import 'crop_details_screen.dart';
import 'listing_names.dart';
import 'marketplace_widgets.dart';
import '../../services/ratings_service.dart' show RatingSummary;
import '../ratings/rate_orders_screen.dart' show RatingCommentsCard, RatingSummaryLine;
import '../../localization/app_phrases.dart';

/// A verified farmer's public profile, as a bulk buyer sees it: who they
/// are, where they farm, and everything they have for sale.
class BuyerFarmerProfileScreen extends StatefulWidget {
  final String farmerId;

  /// The listing the buyer came from, so the screen has something to show
  /// right away.
  final CropData? seed;

  /// True when the profile was opened from [seed]'s own page: that crop is
  /// marked "viewing" and tapping it goes back. False when [seed] is only
  /// there to show something right away (e.g. from the Farmers tab).
  final bool openedFromSeed;

  const BuyerFarmerProfileScreen({super.key, required this.farmerId, this.seed, this.openedFromSeed = true});

  @override
  State<BuyerFarmerProfileScreen> createState() => _BuyerFarmerProfileScreenState();
}

class _BuyerFarmerProfileScreenState extends State<BuyerFarmerProfileScreen> {
  FarmerPublicProfile? _profile;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    // Show what the buyer feed already knows while the profile loads.
    final cached = CropService.lastMarketplaceListings;
    if (widget.seed != null || cached.any((c) => c.farmerId == widget.farmerId)) {
      _profile = FarmerPublicProfile.fromListings(widget.farmerId, cached, seed: widget.seed);
    }
    _load();
    CropService.marketplaceFeedVersion.addListener(_onFeedReloaded);
  }

  @override
  void dispose() {
    CropService.marketplaceFeedVersion.removeListener(_onFeedReloaded);
    super.dispose();
  }

  /// The listings were reloaded somewhere else (e.g. after an order changed
  /// the stock): show the new stock and counts here too.
  void _onFeedReloaded() {
    final profile = _profile;
    if (!mounted || profile == null || _loading) return;
    if (profile.fromServer) {
      // The server's own profile: ask it again for the new stock.
      _load();
    } else {
      setState(() {
        _profile = FarmerPublicProfile.fromListings(
          widget.farmerId,
          CropService.lastMarketplaceListings,
          seed: widget.seed,
        );
      });
    }
  }

  Future<void> _load({bool refreshFeed = false}) async {
    // (Already loading on the first call from initState.)
    if (!_loading || _error != null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      FarmerPublicProfile? profile = await BuyerFarmerService.loadProfile(widget.farmerId);
      if (profile != null) {
        // Newer than the feed's copies: the crop page and the cart use
        // these until the feed is reloaded. Also copy any newly learned
        // farmer / harvest details onto the cached feed.
        markNewerThanFeed(profile.listings);
        CropService.applyProfileToLastListings(profile);
      } else {
        // No profile endpoint on this server (or no data): use the feed.
        var all = CropService.lastMarketplaceListings;
        if (all.isEmpty || refreshFeed) {
          all = await CropService.loadMarketplaceListings();
          // A new feed: every cart line gets its price and stock, not only
          // this farmer's.
          if (mounted) context.read<CartProvider>().syncWithListings(all);
        }
        profile = FarmerPublicProfile.fromListings(widget.farmerId, all, seed: widget.seed);
      }
      if (!mounted) return;
      context.read<CartProvider>().syncWithListings(profile.listings);
      setState(() {
        _profile = profile;
        _loading = false;
      });
    } catch (e) {
      debugPrint('❌ [FarmerProfile] load failed: $e');
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _openCrop(CropData crop) {
    // Coming back from the crop's page to this profile is a plain "back".
    if (widget.openedFromSeed &&
        widget.seed != null &&
        crop.listingId != null &&
        crop.listingId == widget.seed!.listingId) {
      Navigator.pop(context);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => CropDetailsScreen(crop: crop, openedFromFarmerProfile: true)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartProvider>();
    final profile = _profile;

    final Widget body;
    if (BlockedFarmers.isBlocked(widget.farmerId)) {
      body = const MarketplaceMessage(
        icon: Icons.block,
        title: 'You blocked this farmer',
        message: 'Unblock them in Profile → Blocked farmers to see their profile and listings again.',
      );
    } else if (profile == null && _loading) {
      body = const MarketplaceLoading(label: 'Loading farmer profile...');
    } else if (profile == null) {
      body = MarketplaceError(
        error: _error,
        title: "Couldn't load this farmer",
        onRetry: () => _load(refreshFeed: true),
      );
    } else {
      body = _ProfileBody(
        profile: profile,
        seedListingId: widget.openedFromSeed ? widget.seed?.listingId : null,
        loading: _loading,
        refreshError: _error,
        onRetry: () => _load(refreshFeed: true),
        onOpenCrop: _openCrop,
      );
    }

    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
        surfaceTintColor: AppColors.surface,
        elevation: 0,
        title: const TrText('Farmer profile', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        actions: [
          if (!BlockedFarmers.isBlocked(widget.farmerId))
            FarmerSafetyMenu(
              farmerId: widget.farmerId,
              farmerName: profile?.name,
              onBlocked: () {
                if (mounted) Navigator.of(context).maybePop();
              },
            ),
          IconButton(
            tooltip: 'Cart',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CartScreen())),
            icon: Badge(
              isLabelVisible: cart.itemCount > 0,
              label: TrText('${cart.itemCount}'),
              backgroundColor: BuyerColors.orange,
              child: const Icon(Icons.shopping_cart_outlined),
            ),
          ),
        ],
        bottom: _loading && profile != null
            ? PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2, color: BuyerColors.orange, backgroundColor: AppColors.pale(BuyerColors.cream)),
              )
            : null,
      ),
      body: RefreshIndicator(
        color: BuyerColors.orange,
        onRefresh: () => _load(refreshFeed: true),
        child: body,
      ),
    );
  }
}

class _ProfileBody extends StatelessWidget {
  final FarmerPublicProfile profile;
  final String? seedListingId;
  final bool loading;
  final Object? refreshError;
  final VoidCallback onRetry;
  final void Function(CropData) onOpenCrop;

  const _ProfileBody({
    required this.profile,
    required this.seedListingId,
    required this.loading,
    required this.refreshError,
    required this.onRetry,
    required this.onOpenCrop,
  });

  @override
  Widget build(BuildContext context) {
    final listings = profile.listings;
    final needsLogin = refreshError is MarketplaceException && (refreshError as MarketplaceException).needsLogin;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        _Header(profile: profile),
        if (refreshError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: _RefreshErrorBanner(
              message: needsLogin
                  ? (refreshError as MarketplaceException).message
                  : "Couldn't refresh this profile. Showing what was already loaded.",
              onRetry: onRetry,
            ),
          ),
        const SizedBox(height: 16),
        _StatsRow(profile: profile),
        const SizedBox(height: 16),
        _FarmsCard(profile: profile),
        if (profile.isVerified) ...[
          const SizedBox(height: 12),
          const _TrustNote(),
        ],
        // Ratings with the latest comments (the server shows them from 3
        // revealed Ratings).
        if (profile.listings.any((l) => l.farmerRating != null)) ...[
          const SizedBox(height: 12),
          RatingCommentsCard(
            summary: profile.listings.map((l) => l.farmerRating).whereType<RatingSummary>().firstOrNull,
          ),
        ],
        const SizedBox(height: 22),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const Flexible(
                child: TrText('Crops for sale', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 8),
              if (listings.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: AppColors.pale(BuyerColors.cream), borderRadius: BorderRadius.circular(10)),
                  child: TrText(
                    '${listings.length}',
                    style: const TextStyle(color: BuyerColors.orange, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (listings.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _EmptyCrops(loading: loading),
          )
        else
          for (final crop in listings)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: _CropTile(
                crop: crop,
                highlighted: seedListingId != null && crop.listingId == seedListingId,
                onTap: () => onOpenCrop(crop),
              ),
            ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Header: cover, avatar, name, verified, location
// ---------------------------------------------------------------------------

class _Header extends StatelessWidget {
  final FarmerPublicProfile profile;
  const _Header({required this.profile});

  @override
  Widget build(BuildContext context) {
    final farmName = profile.farms.map((f) => f.name).whereType<String>().firstOrNull;
    // The farmer's own name. The listings feed sends only the farm's name,
    // so until the farmer's name is known (from a chat with them or the
    // server) the title says "Farmer" and the farm name stays on its own line
    // below, never passed off as the farmer's name.
    final title = profile.name ?? 'Farmer';
    final subtitle = farmName;
    final cover = profile.coverPhotoUrl;

    return Container(
      color: AppColors.surface,
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              SizedBox(
                height: 130,
                width: double.infinity,
                child: cover == null
                    ? const _CoverFallback()
                    : Image(
                        image: StableNetworkImage(cover),
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) => const _CoverFallback(),
                      ),
              ),
              Positioned(
                left: 20,
                bottom: -44,
                child: FarmerAvatar(photoUrl: profile.photoUrl, name: profile.name, size: 92, border: true),
              ),
            ],
          ),
          // Message and Save sit to the right of the avatar. The box is at
          // least as tall as the part of the avatar below the cover.
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(124, 6, 8, 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: MessageFarmerButton(farmerId: profile.farmerId, farmerName: profile.name),
                  ),
                  const SizedBox(width: 4),
                  SaveFarmerButton(farmerId: profile.farmerId, farmerName: profile.name ?? farmName),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    TrText(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                    // Shrinks instead of overflowing at the largest text size.
                    if (profile.isVerified)
                      const FittedBox(fit: BoxFit.scaleDown, child: VerifiedBadge(label: 'Verified farmer')),
                  ],
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  _Line(icon: Icons.agriculture_outlined, text: subtitle),
                ],
                // The Farmer's Ratings from every Buyer and Mover (server).
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: RatingSummaryLine(
                    summary: profile.listings.map((l) => l.farmerRating).whereType<RatingSummary>().firstOrNull,
                  ),
                ),
                const SizedBox(height: 4),
                _Line(
                  icon: Icons.place_outlined,
                  text: profile.location ?? 'Location not shared yet',
                  muted: profile.location == null,
                ),
                if (profile.cropTypes.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _Line(icon: Icons.eco_outlined, text: 'Grows ${profile.cropTypes.take(4).join(', ')}'),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CoverFallback extends StatelessWidget {
  const _CoverFallback();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [BuyerColors.cream, Color(0xFFFFD9A8)],
        ),
      ),
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 24),
      child: Icon(Icons.agriculture, size: 84, color: BuyerColors.orange.withValues(alpha: 0.18)),
    );
  }
}

class _Line extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool muted;
  const _Line({required this.icon, required this.text, this.muted = false});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 16, color: AppColors.ink(Colors.grey.shade600))),
        const SizedBox(width: 6),
        Expanded(
          child: TrText(
            text,
            style: TextStyle(
              color: muted ? Colors.grey[500] : AppColors.ink(Colors.grey.shade800),
              fontStyle: muted ? FontStyle.italic : FontStyle.normal,
              fontSize: 13.5,
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Stats, farms, trust note
// ---------------------------------------------------------------------------

class _StatsRow extends StatelessWidget {
  final FarmerPublicProfile profile;
  const _StatsRow({required this.profile});

  @override
  Widget build(BuildContext context) {
    final onSale = profile.listings.where((c) => SaleStatusResolver.of(c) == SaleStatus.onSale).length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(child: _Stat(value: '${profile.listings.length}', label: 'Listings', icon: Icons.storefront_outlined)),
          const SizedBox(width: 10),
          Expanded(
            child: _Stat(
              value: profile.totalAvailableKg > 0 ? BuyerFormat.kg(profile.totalAvailableKg) : '—',
              label: 'Available',
              icon: Icons.inventory_2_outlined,
            ),
          ),
          const SizedBox(width: 10),
          // The rest are Pre-order (still growing).
          Expanded(child: _Stat(value: '$onSale', label: 'On sale', icon: Icons.check_circle_outline)),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  const _Stat({required this.value, required this.label, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.pale(BuyerColors.cream),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: BuyerColors.creamBorder),
      ),
      child: Column(
        children: [
          Icon(icon, size: 20, color: BuyerColors.orange),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: TrText(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ),
          // One line that shrinks, instead of breaking a word at large text.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: TrText(label, maxLines: 1, style: TextStyle(color: AppColors.ink(Colors.grey.shade700), fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

class _FarmsCard extends StatelessWidget {
  final FarmerPublicProfile profile;
  const _FarmsCard({required this.profile});

  @override
  Widget build(BuildContext context) {
    final farms = profile.farms;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEDEEF0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.agriculture_outlined, size: 19, color: BuyerColors.orange),
              const SizedBox(width: 8),
              TrText(farms.length > 1 ? 'Farms' : 'Farm', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 10),
          if (farms.isEmpty)
            TrText(
              "Farm details haven't been shared yet.",
              style: TextStyle(color: Colors.grey[500], fontStyle: FontStyle.italic, fontSize: 13),
            )
          else
            for (var i = 0; i < farms.length; i++) ...[
              if (i > 0) const Divider(height: 20),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TrText(farms[i].name ?? 'Farm ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (farms[i].location != null) ...[
                    const SizedBox(height: 3),
                    _Line(icon: Icons.place_outlined, text: farms[i].location!),
                  ],
                  if (farms[i].sizeHectares != null && farms[i].sizeHectares! > 0) ...[
                    const SizedBox(height: 3),
                    _Line(icon: Icons.straighten, text: '${_hectares(farms[i].sizeHectares!)} hectares'),
                  ],
                ],
              ),
            ],
        ],
      ),
    );
  }

  static String _hectares(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

class _TrustNote extends StatelessWidget {
  const _TrustNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: BuyerColors.verified.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.verified_user_outlined, color: BuyerColors.verified, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: TrText(
              "AniHatid checked this farmer's ID and farm documents before they could sell.",
              style: TextStyle(color: Colors.green[900], fontSize: 12.5, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class _RefreshErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _RefreshErrorBanner({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(color: Colors.red[50], borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Icon(Icons.cloud_off, size: 18, color: Colors.red[700]),
          const SizedBox(width: 8),
          Expanded(child: TrText(message, style: TextStyle(color: Colors.red[800], fontSize: 12.5))),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(foregroundColor: BuyerColors.orange),
            child: const TrText('Retry'),
          ),
        ],
      ),
    );
  }
}

class _EmptyCrops extends StatelessWidget {
  final bool loading;
  const _EmptyCrops({required this.loading});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          Icon(Icons.eco_outlined, size: 44, color: Colors.grey[350]),
          const SizedBox(height: 8),
          TrText(
            loading ? 'Loading crops...' : 'No crops for sale right now',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          if (!loading) ...[
            const SizedBox(height: 4),
            TrText(
              'Check back later: new harvests show up here when this farmer lists them.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// One crop for sale
// ---------------------------------------------------------------------------

class _CropTile extends StatelessWidget {
  final CropData crop;
  final bool highlighted;
  final VoidCallback onTap;
  const _CropTile({required this.crop, required this.highlighted, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final preOrder = SaleStatusResolver.of(crop) == SaleStatus.preOrder;
    final unavailable = CartProvider.unavailableLabel(crop);
    final inCartKg = context.watch<CartProvider>().quantityFor(crop.listingId);
    final days = CropStatusResolver.daysToHarvest(crop);
    final stage = CropStatusResolver.readableStage(crop.growthStage);

    // The harvest date, else the farmer's latest growth stage; never a guess.
    final String when;
    if (preOrder && days != null && days > 0) {
      when = 'Harvest ${BuyerFormat.relativeDays(days)}';
    } else if (crop.hasHarvestDate) {
      when = 'Harvest ${BuyerFormat.date(crop.harvestDate)}';
    } else if (stage.isNotEmpty) {
      when = 'Stage: $stage';
    } else {
      when = 'Harvest date not set';
    }
    final stock = !crop.hasAvailableKg
        ? 'Stock not set'
        : (crop.availableKg <= 0 ? 'Sold out' : '${BuyerFormat.kg(crop.availableKg)} left');

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: highlighted ? BuyerColors.orange : const Color(0xFFEDEEF0),
              width: highlighted ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(width: 84, height: 84, child: CropPhoto(crop: crop, iconSize: 34)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: TrText(
                            crop.buyerTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                        ),
                        if (highlighted) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: TrText(
                              '• viewing',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: Colors.grey[500], fontSize: 12),
                            ),
                          ),
                        ],
                      ],
                    ),
                    // The farmer's own listing title ("White"), when it adds something.
                    if (crop.buyerDescription != null)
                      TrText(
                        crop.buyerDescription!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12.5),
                      ),
                    const SizedBox(height: 4),
                    // On sale / Pre-order; shrinks to fit at large text sizes.
                    SaleStatusBadge(crop: crop, compact: true),
                    const SizedBox(height: 5),
                    TrText(
                      '$when • $stock',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: unavailable != null ? Colors.red[700] : AppColors.ink(Colors.grey.shade700),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 4),
                    TrText(
                      BuyerFormat.pricePerKg(crop.price),
                      style: const TextStyle(color: BuyerColors.orange, fontWeight: FontWeight.bold, fontSize: 14.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _AddButton(crop: crop, unavailable: unavailable, inCartKg: inCartKg),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  final CropData crop;
  final String? unavailable;
  final double inCartKg;
  const _AddButton({required this.crop, required this.unavailable, required this.inCartKg});

  @override
  Widget build(BuildContext context) {
    final blocked = unavailable != null;
    final inCart = inCartKg > 0;
    return Tooltip(
      message: unavailable ?? (inCart ? 'In cart: ${BuyerFormat.kg(inCartKg)}' : 'Add to cart'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkResponse(
            onTap: blocked ? null : () => showAddToCartSheet(context, crop),
            radius: 26,
            // A 48 px area to tap; the circle keeps its size.
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: blocked ? Colors.grey[200] : (inCart ? BuyerColors.orange : BuyerColors.cream),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    blocked ? Icons.block : (inCart ? Icons.shopping_cart : Icons.add_shopping_cart),
                    color: blocked ? Colors.grey : (inCart ? Colors.white : BuyerColors.orange),
                    size: 21,
                  ),
                ),
              ),
            ),
          ),
          if (inCart) ...[
            TrText(
              BuyerFormat.kg(inCartKg),
              style: const TextStyle(color: BuyerColors.orange, fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ],
        ],
      ),
    );
  }
}
