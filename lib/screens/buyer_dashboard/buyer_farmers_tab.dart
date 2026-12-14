import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/cart_provider.dart';
import '../../services/buyer_saved_farmers.dart';
import '../../services/crop_service.dart';
import '../../utils/crop_icons.dart';
import '../../utils/crop_status.dart';
import 'add_to_cart_sheet.dart';
import 'buyer_farmer_profile_screen.dart';
import 'buyer_messages.dart';
import 'buyer_order_notifications.dart';
import 'cart_screen.dart';
import 'crop_details_screen.dart';
import 'listing_names.dart';
import 'marketplace_widgets.dart';

// ---------------------------------------------------------------------------
// Grouping: one card per farmer
// ---------------------------------------------------------------------------

/// One card on the Farmers tab: a farmer (or a farm, or "Other sellers")
/// and the listings they have for sale.
class FarmerGroup {
  /// `farmer:<id>`, `farm:<farm name>` or [otherKey].
  final String key;

  /// Only set for verified farmers (the feed sends no id for the others).
  final String? farmerId;
  final List<CropData> listings;

  const FarmerGroup({required this.key, this.farmerId, required this.listings});

  /// Key of the "Other sellers" group (listings with no farmer and no farm).
  static const String otherKey = 'other';

  bool get isOther => key == otherKey;

  /// The first non-empty value of [pick] among the listings.
  String? _first(String? Function(CropData crop) pick) {
    for (final crop in listings) {
      final value = pick(crop)?.trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  String? get farmerName => _first((c) => c.farmerName);
  String? get farmName => _first((c) => c.farmName);
  String? get location => _first((c) => c.farmLocation);
  String? get photoUrl => _first((c) => c.farmerPhotoUrl);
  bool get isVerified => !isOther && listings.any((c) => c.farmerVerified);

  /// The real name the server sent (farmer, else farm), or null. The app
  /// never makes up a name.
  String? get knownName => isOther ? null : (farmerName ?? farmName);

  /// Name shown on the card.
  String get displayName {
    if (isOther) return 'Other sellers';
    return knownName ?? (isVerified ? 'Verified farmer' : 'Farmer');
  }

  /// Total kg for sale now, over all listings that have stock.
  double get availableKg => listings
      .where((c) => c.hasAvailableKg && c.availableKg > 0)
      .fold(0.0, (sum, c) => sum + c.availableKg);

  /// Distinct crop types for sale ("Onion", "Peanut"), in feed order.
  List<String> get cropTypes {
    final seen = <String>{};
    final types = <String>[];
    for (final crop in listings) {
      final type = crop.buyerTitle;
      if (type.isNotEmpty && seen.add(type.toLowerCase())) types.add(type);
    }
    return types;
  }

  /// "3 crops · 1,250 kg available"
  String get summary {
    final count = '${listings.length} ${listings.length == 1 ? 'crop' : 'crops'}';
    final String stock;
    if (availableKg > 0) {
      stock = '${BuyerFormat.kg(availableKg)} available';
    } else if (listings.any((c) => c.hasAvailableKg)) {
      stock = 'sold out';
    } else {
      stock = 'stock not set yet';
    }
    return '$count · $stock';
  }

  /// True when every search word is found in this farmer's name, farm,
  /// location or crops.
  bool matches(List<String> words) {
    if (words.isEmpty) return true;
    final text = listings.map((c) => c.buyerSearchText).join(' ');
    return words.every(text.contains);
  }

  /// The listings, with the ones matching the search words first.
  List<CropData> listingsMatchingFirst(List<String> words) {
    if (words.isEmpty) return listings;
    bool hit(CropData c) => words.every(c.buyerSearchText.contains);
    return [...listings.where(hit), ...listings.where((c) => !hit(c))];
  }
}

/// Lower-case search words of [query] ("Red onion" -> ["red", "onion"]).
List<String> farmerSearchWords(String query) =>
    query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

/// Groups [listings] by farmer, in the order the Farmers tab shows them.
///
/// - The key is the farmer id. Listings without one are grouped by farmer
///   name, else by farm name, and the rest go into one "Other sellers"
///   group, always last.
/// - Order: [saved] farmers first, then the most crops for sale, then by
///   name, then by key (so the order stays the same between refreshes).
List<FarmerGroup> groupListingsByFarmer(List<CropData> listings, {Set<String> saved = const {}}) {
  final byKey = <String, List<CropData>>{};
  final farmerIds = <String, String>{};
  for (final crop in listings) {
    final id = crop.farmerId?.trim();
    final name = crop.farmerName?.trim();
    final farm = crop.farmName?.trim();
    final String key;
    if (id != null && id.isNotEmpty) {
      key = 'farmer:$id';
      farmerIds[key] = id;
    } else if (name != null && name.isNotEmpty) {
      key = 'name:${name.toLowerCase()}';
    } else if (farm != null && farm.isNotEmpty) {
      key = 'farm:${farm.toLowerCase()}';
    } else {
      key = FarmerGroup.otherKey;
    }
    byKey.putIfAbsent(key, () => []).add(crop);
  }

  final groups = [
    for (final entry in byKey.entries)
      FarmerGroup(key: entry.key, farmerId: farmerIds[entry.key], listings: entry.value),
  ];

  groups.sort((a, b) {
    if (a.isOther != b.isOther) return a.isOther ? 1 : -1;
    final aSaved = a.farmerId != null && saved.contains(a.farmerId);
    final bSaved = b.farmerId != null && saved.contains(b.farmerId);
    if (aSaved != bSaved) return aSaved ? -1 : 1;
    final byCount = b.listings.length.compareTo(a.listings.length);
    if (byCount != 0) return byCount;
    final byName = a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    if (byName != 0) return byName;
    return a.key.compareTo(b.key);
  });
  return groups;
}

// ---------------------------------------------------------------------------
// The tab
// ---------------------------------------------------------------------------

/// "Farmers" tab of the bulk buyer dashboard: who sells what. One card per
/// farmer with their crops for sale, saved farmers first.
class BuyerFarmersTab extends StatefulWidget {
  final Future<List<CropData>> listingsFuture;
  final Future<void> Function() onRefresh;

  const BuyerFarmersTab({super.key, required this.listingsFuture, required this.onRefresh});

  @override
  State<BuyerFarmersTab> createState() => _BuyerFarmersTabState();
}

class _BuyerFarmersTabState extends State<BuyerFarmersTab> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  bool _savedOnly = false;

  /// The saved farmers the cards are sorted by (saved first). Taken when
  /// the listings load or refresh, not on every heart tap, so a card never
  /// jumps away from under the buyer's finger.
  Set<String> _savedForOrder = const {};
  Future<List<CropData>>? _orderedListings;
  bool _orderedWithSavedLoaded = false;

  Set<String> _savedForSorting() {
    final saved = SavedFarmers.instance;
    // Also once when the saved farmers finish loading after the listings.
    if (!identical(_orderedListings, widget.listingsFuture) || (saved.isLoaded && !_orderedWithSavedLoaded)) {
      _orderedListings = widget.listingsFuture;
      _orderedWithSavedLoaded = saved.isLoaded;
      _savedForOrder = saved.ids;
    }
    return _savedForOrder;
  }

  @override
  void initState() {
    super.initState();
    // Safe to call again (the dashboard does it too). After the first frame,
    // because loading notifies the hearts, which must not happen mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) SavedFarmers.instance.attach(buyerAccountId());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: const Text('Farmers', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: false,
        actions: const [_CartButton(), BuyerNotificationBell(), SizedBox(width: 4)],
      ),
      body: ListenableBuilder(
        listenable: SavedFarmers.instance,
        builder: (context, _) => FutureBuilder<List<CropData>>(
          future: widget.listingsFuture,
          builder: (context, snapshot) {
            // While refreshing, the old list stays on screen.
            final failed = snapshot.hasError && snapshot.connectionState == ConnectionState.done;
            final all = failed ? null : snapshot.data;
            final groups = all == null
                ? const <FarmerGroup>[]
                : groupListingsByFarmer(all, saved: _savedForSorting());

            return Column(
              children: [
                _buildSearchBar(groups, enabled: all != null),
                Expanded(
                  child: RefreshIndicator(
                    color: BuyerColors.orange,
                    onRefresh: widget.onRefresh,
                    child: _buildBody(snapshot, all, groups, failed: failed),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSearchBar(List<FarmerGroup> groups, {required bool enabled}) {
    // Every saved farmer, also those with nothing for sale right now.
    final savedCount = SavedFarmers.instance.ids.length;

    Widget chip(String label, bool selected, VoidCallback onTap) {
      return ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: enabled ? (_) => onTap() : null,
        selectedColor: BuyerColors.orange,
        backgroundColor: Colors.grey[100],
        showCheckmark: false,
        labelStyle: TextStyle(
          color: selected ? Colors.white : Colors.black87,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          fontSize: 12.5,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Colors.grey[200]!)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _searchController,
            onChanged: (value) => setState(() => _query = value),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search farmer, farm, place or crop',
              hintMaxLines: 1,
              prefixIcon: const Icon(Icons.search, color: Colors.grey),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(tooltip: 'Clear search', icon: const Icon(Icons.close), onPressed: _clearSearch),
              filled: true,
              fillColor: Colors.grey[100],
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 8),
          // Wraps instead of overflowing at large text sizes.
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              chip(enabled ? 'All (${groups.length})' : 'All', !_savedOnly, () => setState(() => _savedOnly = false)),
              chip(enabled ? 'Saved ($savedCount)' : 'Saved', _savedOnly, () => setState(() => _savedOnly = true)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    AsyncSnapshot<List<CropData>> snapshot,
    List<CropData>? all,
    List<FarmerGroup> groups, {
    required bool failed,
  }) {
    if (failed) {
      return MarketplaceError(error: snapshot.error, title: "Couldn't load farmers", onRetry: widget.onRefresh);
    }
    if (all == null) return const MarketplaceLoading(label: 'Loading farmers...');

    final words = farmerSearchWords(_query);
    final saved = SavedFarmers.instance;
    final shown = [
      for (final group in groups)
        if ((!_savedOnly || saved.isSaved(group.farmerId)) && group.matches(words)) group,
    ];
    // Saved farmers with nothing in the listings (sold out, or not selling
    // now). They have no crops to search, so they only show without a search.
    final onSale = {for (final group in groups) group.farmerId};
    final resting = (_savedOnly && words.isEmpty)
        ? saved.ids.where((id) => !onSale.contains(id)).toList()
        : const <String>[];

    if (groups.isEmpty && resting.isEmpty) {
      return const MarketplaceMessage(
        icon: Icons.groups_outlined,
        title: 'No farmers yet',
        message: 'When farmers list crops for sale, they will appear here. Pull down to refresh.',
      );
    }

    if (shown.isEmpty && resting.isEmpty) {
      if (_savedOnly && words.isEmpty) {
        return MarketplaceMessage(
          icon: Icons.favorite_border,
          title: 'No saved farmers yet',
          message: 'Tap the heart on a farmer\'s card to keep them here.',
          action: TextButton(
            onPressed: () => setState(() => _savedOnly = false),
            child: const Text('Show all farmers', style: TextStyle(color: BuyerColors.orange)),
          ),
        );
      }
      return MarketplaceMessage(
        icon: Icons.search_off,
        title: 'No matching farmers',
        message: 'Try another farmer, farm, place or crop.',
        action: TextButton(
          onPressed: () {
            _clearSearch();
            setState(() => _savedOnly = false);
          },
          child: const Text('Show all farmers', style: TextStyle(color: BuyerColors.orange)),
        ),
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      itemCount: shown.length + (resting.isEmpty ? 0 : 1),
      separatorBuilder: (context, index) => const SizedBox(height: 14),
      itemBuilder: (context, index) => index < shown.length
          ? _FarmerCard(
              key: ValueKey(shown[index].key),
              group: shown[index],
              searchWords: words,
            )
          : _RestingSavedFarmers(farmerIds: resting),
    );
  }
}

/// Cart icon with the number of cart lines.
class _CartButton extends StatelessWidget {
  const _CartButton();

  @override
  Widget build(BuildContext context) {
    final count = context.watch<CartProvider>().itemCount;
    return IconButton(
      tooltip: 'Cart',
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CartScreen())),
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text('$count'),
        backgroundColor: Colors.red,
        child: const Icon(Icons.shopping_cart_outlined, color: Colors.orange),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Farmer card
// ---------------------------------------------------------------------------

/// Opens the farmer's profile. [seed] (one of their listings) gives the
/// screen something to show while the profile loads.
void _openProfile(BuildContext context, String farmerId, {CropData? seed}) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => BuyerFarmerProfileScreen(
        farmerId: farmerId,
        seed: seed,
        // Not opened from that crop's page, so its tile opens it normally.
        openedFromSeed: false,
      ),
    ),
  );
}

class _FarmerCard extends StatelessWidget {
  final FarmerGroup group;
  final List<String> searchWords;

  const _FarmerCard({super.key, required this.group, required this.searchWords});

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: BuyerColors.creamBorder),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FarmerHeader(group: group),
          _CropStrip(listings: group.listingsMatchingFirst(searchWords)),
          if (group.farmerId != null) ...[
            const Divider(height: 1, color: Color(0xFFF0F0F0)),
            _FarmerFooter(
              farmerId: group.farmerId!,
              farmerName: group.knownName,
              onViewProfile: () => _openProfile(context, group.farmerId!, seed: group.listings.first),
            ),
          ],
        ],
      ),
    );
  }
}

class _FarmerHeader extends StatelessWidget {
  final FarmerGroup group;
  const _FarmerHeader({required this.group});

  @override
  Widget build(BuildContext context) {
    final location = group.location;
    // Before names are deployed every farmer is "Verified farmer": then the
    // crop chips are what tells them apart, so they get more weight.
    final prominentCrops = group.knownName == null;

    return Material(
      color: BuyerColors.cream,
      child: InkWell(
        onTap: group.farmerId == null
            ? null
            : () => _openProfile(context, group.farmerId!, seed: group.listings.first),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _GroupAvatar(group: group),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // The verified tick follows the last word of the name.
                        Text.rich(
                          TextSpan(
                            text: group.displayName,
                            children: [
                              if (group.isVerified)
                                const WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Padding(
                                    padding: EdgeInsets.only(left: 4),
                                    child: VerifiedBadge(compact: true),
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5),
                        ),
                        const SizedBox(height: 2),
                        _IconLine(
                          icon: group.isOther ? Icons.info_outline : Icons.place_outlined,
                          text: group.isOther
                              ? 'Listings without farmer details'
                              : (location ?? 'Location not shared yet'),
                          muted: group.isOther || location == null,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          group.summary,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.grey[800], fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  if (group.farmerId != null)
                    SaveFarmerButton(farmerId: group.farmerId!, farmerName: group.knownName)
                  else
                    const SizedBox(width: 8),
                ],
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _CropTypeChips(group: group, prominent: prominentCrops),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The farmer's photo or initials. Without a photo or a name, the emoji of
/// their main crop, so cards of unnamed farmers still look different.
class _GroupAvatar extends StatelessWidget {
  final FarmerGroup group;
  const _GroupAvatar({required this.group});

  static const double _size = 52;

  @override
  Widget build(BuildContext context) {
    if (!group.isOther && (group.photoUrl != null || group.knownName != null)) {
      return FarmerAvatar(photoUrl: group.photoUrl, name: group.knownName, size: _size);
    }
    final first = group.listings.first;
    return Container(
      width: _size,
      height: _size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: BuyerColors.creamBorder),
      ),
      child: group.isOther
          ? const Icon(Icons.storefront_outlined, color: BuyerColors.orange, size: 26)
          : Text(
              CropIcons.cropIconForAny([first.cropTypeName, first.name]).emoji,
              // Fixed size: it is a picture, not text to read.
              textScaler: TextScaler.noScaling,
              style: const TextStyle(fontSize: 24),
            ),
    );
  }
}

class _IconLine extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool muted;
  const _IconLine({required this.icon, required this.text, this.muted = false});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 14, color: Colors.grey[600]),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: muted ? Colors.grey[500] : Colors.grey[700],
              fontStyle: muted ? FontStyle.italic : FontStyle.normal,
              fontSize: 12.5,
            ),
          ),
        ),
      ],
    );
  }
}

/// "🧅 Onion", "🥜 Peanut" ... (at most [_maxShown], then "+3 more").
class _CropTypeChips extends StatelessWidget {
  final FarmerGroup group;
  final bool prominent;
  const _CropTypeChips({required this.group, required this.prominent});

  static const int _maxShown = 6;

  @override
  Widget build(BuildContext context) {
    final types = group.cropTypes;
    final shown = types.take(_maxShown).toList();
    final extra = types.length - shown.length;

    Widget chip(String text) => Container(
          padding: EdgeInsets.symmetric(horizontal: prominent ? 10 : 8, vertical: prominent ? 5 : 3),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: prominent ? BuyerColors.orange.withValues(alpha: 0.45) : BuyerColors.creamBorder,
            ),
          ),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: prominent ? 13.5 : 12,
              fontWeight: prominent ? FontWeight.w600 : FontWeight.w500,
              color: prominent ? Colors.black87 : Colors.grey[800],
            ),
          ),
        );

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final type in shown) chip('${CropIcons.cropIconFor(type).emoji} $type'),
        if (extra > 0) chip('+$extra more'),
      ],
    );
  }
}

/// "View profile" and "Message" buttons of a farmer's card.
class _FarmerFooter extends StatelessWidget {
  final String farmerId;
  final String? farmerName;
  final VoidCallback onViewProfile;
  const _FarmerFooter({required this.farmerId, this.farmerName, required this.onViewProfile});

  @override
  Widget build(BuildContext context) {
    final profile = OutlinedButton.icon(
      onPressed: onViewProfile,
      icon: const Icon(Icons.person_outline, size: 18),
      label: const Text('View profile', maxLines: 1, overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(
        foregroundColor: BuyerColors.orange,
        side: const BorderSide(color: BuyerColors.creamBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
    final message = MessageFarmerButton(farmerId: farmerId, farmerName: farmerName);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Side by side when each button gets about 150 px at this text
          // size; otherwise one under the other, full width.
          final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
          if (constraints.maxWidth >= 300 * textScale) {
            return Row(
              children: [
                Expanded(child: profile),
                const SizedBox(width: 10),
                Expanded(child: message),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [profile, const SizedBox(height: 6), message],
          );
        },
      ),
    );
  }
}

/// Saved farmers with nothing in the listings right now (sold out, or not
/// selling this season), under the Saved chip. They stay saved, so the
/// buyer can still see their profile, message them or remove them.
class _RestingSavedFarmers extends StatelessWidget {
  final List<String> farmerIds;
  const _RestingSavedFarmers({required this.farmerIds});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Nothing for sale right now',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        const SizedBox(height: 2),
        Text(
          farmerIds.length == 1
              ? 'This farmer stays saved. You can still message them or see their profile.'
              : 'These farmers stay saved. You can still message them or see their profile.',
          style: TextStyle(color: Colors.grey[700], fontSize: 12.5),
        ),
        for (final id in farmerIds) ...[
          const SizedBox(height: 10),
          _RestingFarmerCard(key: ValueKey('saved:$id'), farmerId: id),
        ],
      ],
    );
  }
}

class _RestingFarmerCard extends StatelessWidget {
  final String farmerId;
  const _RestingFarmerCard({super.key, required this.farmerId});

  @override
  Widget build(BuildContext context) {
    void openProfile() => _openProfile(context, farmerId);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: BuyerColors.creamBorder),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: BuyerColors.cream,
            child: InkWell(
              onTap: openProfile,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white,
                        border: Border.all(color: BuyerColors.creamBorder),
                      ),
                      child: const Icon(Icons.person_outline, color: BuyerColors.orange),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // The feed has no name for a farmer with nothing
                          // listed, and the app never makes one up.
                          Text(
                            'Saved farmer',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          SizedBox(height: 2),
                          _IconLine(icon: Icons.inventory_2_outlined, text: 'No crops listed right now', muted: true),
                        ],
                      ),
                    ),
                    SaveFarmerButton(farmerId: farmerId),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF0F0F0)),
          _FarmerFooter(farmerId: farmerId, onViewProfile: openProfile),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Crop tiles
// ---------------------------------------------------------------------------

/// The farmer's crops, side by side, scrolling sideways.
class _CropStrip extends StatelessWidget {
  final List<CropData> listings;
  const _CropStrip({required this.listings});

  @override
  Widget build(BuildContext context) {
    // Wider tiles at large text sizes, so names and prices still fit.
    final tileWidth = MediaQuery.textScalerOf(context).scale(150).clamp(150.0, 240.0);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(12),
      // Every tile as tall as the tallest one, without a fixed height.
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < listings.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              SizedBox(width: tileWidth, child: _CropTile(crop: listings[i])),
            ],
          ],
        ),
      ),
    );
  }
}

class _CropTile extends StatelessWidget {
  final CropData crop;
  const _CropTile({required this.crop});

  @override
  Widget build(BuildContext context) {
    final status = CropStatusResolver.of(crop);
    final description = crop.buyerDescription;
    final unavailable = CartProvider.unavailableLabel(crop);

    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFEDEEF0)),
      ),
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CropDetailsScreen(crop: crop))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: 84, child: CropPhoto(crop: crop, iconSize: 34)),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    crop.buyerTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  if (description != null)
                    Text(
                      description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.grey[600], fontSize: 12),
                    ),
                  const SizedBox(height: 6),
                  // Shrinks instead of overflowing at large text sizes.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: CropStatusBadge(status: status),
                  ),
                ],
              ),
            ),
            // Keeps the price row at the bottom when a neighbour is taller.
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 6, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          BuyerFormat.pricePerKg(crop.price),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: BuyerColors.orange, fontWeight: FontWeight.bold, fontSize: 13.5),
                        ),
                        Text(
                          unavailable ?? '${BuyerFormat.kg(crop.availableKg)} left',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: unavailable != null ? Colors.red[700] : Colors.grey[600],
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  _AddToCartCircle(crop: crop, unavailable: unavailable),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Round add-to-cart button: + / in cart / blocked.
class _AddToCartCircle extends StatelessWidget {
  final CropData crop;
  final String? unavailable;
  const _AddToCartCircle({required this.crop, required this.unavailable});

  @override
  Widget build(BuildContext context) {
    final inCartKg = context.watch<CartProvider>().quantityFor(crop.listingId);
    final blocked = unavailable != null;
    final inCart = inCartKg > 0;
    return Tooltip(
      message: unavailable ?? (inCart ? 'In cart: ${BuyerFormat.kg(inCartKg)}' : 'Add to cart'),
      child: InkResponse(
        // Blocked listings still open the sheet, which explains why.
        onTap: () => showAddToCartSheet(context, crop),
        radius: 24,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: blocked ? Colors.grey[200] : (inCart ? BuyerColors.orange : BuyerColors.cream),
            shape: BoxShape.circle,
          ),
          child: Icon(
            blocked ? Icons.block : (inCart ? Icons.shopping_cart : Icons.add_shopping_cart),
            color: blocked ? Colors.grey : (inCart ? Colors.white : BuyerColors.orange),
            size: 19,
          ),
        ),
      ),
    );
  }
}
