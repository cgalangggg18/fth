import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../providers/cart_provider.dart';
import '../../services/crop_service.dart';
import '../../utils/crop_status.dart';
import '../../utils/number_input.dart';
import 'listing_names.dart';
import 'marketplace_widgets.dart';
import '../../localization/app_phrases.dart';

/// Which listings the Browse chips show (harvest window): all, On sale
/// (ready now), Pre-orders harvesting within the next 7 days, or all
/// Pre-orders (upcoming). See [SaleStatusResolver].
enum SaleFilter { all, onSale, thisWeek, preOrder }

extension SaleFilterLabel on SaleFilter {
  String get label {
    switch (this) {
      case SaleFilter.all:
        return 'All';
      case SaleFilter.onSale:
        return SaleStatusResolver.label(SaleStatus.onSale);
      case SaleFilter.thisWeek:
        return 'Harvesting this week';
      case SaleFilter.preOrder:
        return SaleStatusResolver.label(SaleStatus.preOrder);
    }
  }
}

/// How the Browse tab orders the listings.
enum BrowseSort { recommended, lowestPrice, mostStock, soonestHarvest }

extension BrowseSortLabel on BrowseSort {
  String get label {
    switch (this) {
      case BrowseSort.recommended:
        return 'Recommended';
      case BrowseSort.lowestPrice:
        return 'Lowest price';
      case BrowseSort.mostStock:
        return 'Most stock';
      case BrowseSort.soonestHarvest:
        return 'Soonest harvest';
    }
  }

  String get hint {
    switch (this) {
      case BrowseSort.recommended:
        return 'The marketplace order';
      case BrowseSort.lowestPrice:
        return 'Cheapest price per kg first';
      case BrowseSort.mostStock:
        return 'Most kg you can order first';
      case BrowseSort.soonestHarvest:
        return 'On sale first, then the nearest harvest date';
    }
  }
}

/// City and province read from a farm location written as
/// "Brgy. X, City, Province": the last part is the province and the part
/// before it is the city. Missing parts are null.
class ListingPlace {
  final String? city;
  final String? province;

  const ListingPlace({this.city, this.province});

  static ListingPlace parse(String? location) {
    final List<String> parts = (location ?? '')
        .split(',')
        .map((String part) => part.trim())
        .where((String part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return const ListingPlace();
    final String? beforeProvince = parts.length >= 2 ? parts[parts.length - 2] : null;
    return ListingPlace(
      province: parts.last,
      // "Brgy. X, Province" has no town: the barangay is not a city.
      city: (beforeProvince == null || beforeProvince.startsWith('Brgy.')) ? null : beforeProvince,
    );
  }

  static ListingPlace of(CropData crop) => parse(crop.farmLocation);

  bool get isEmpty => city == null && province == null;
}

/// Kg a buyer can order now: 0 when the listing can't be ordered.
double orderableKg(CropData crop) =>
    CartProvider.unavailableLabel(crop) == null ? CartProvider.maxKgFor(crop) : 0;

/// True when the listing can go in the cart (has an id and stock).
bool isOrderable(CropData crop) => CartProvider.unavailableLabel(crop) == null;

/// The Browse tab's search filters and sort order. Immutable: use [copyWith].
class BrowseFilters {
  const BrowseFilters({
    this.sale = SaleFilter.all,
    this.sort = BrowseSort.recommended,
    this.province,
    this.city,
    this.minPrice,
    this.maxPrice,
    this.inStockOnly = false,
    this.minKg,
    this.category,
    this.freshOnly = false,
    this.harvestFrom,
    this.harvestTo,
  });

  final SaleFilter sale;
  final BrowseSort sort;
  final String? province;
  final String? city;
  final double? minPrice;
  final double? maxPrice;
  final bool inStockOnly;

  /// Minimum orderable volume in kg, or null for any.
  final double? minKg;

  /// A Produce Category key (`fruit`, `vegetable`, …; the server's
  /// `category` filter, capstone tickets 06 and 25), or null for all.
  final String? category;

  /// Only harvests whose Freshness is `fresh` (an estimate).
  final bool freshOnly;

  /// Pre-orders whose harvesting window overlaps these days (the server's
  /// `harvest_from` / `harvest_to`); listings with stock are left out.
  final DateTime? harvestFrom;
  final DateTime? harvestTo;

  /// Nothing is filtered and the server order is kept.
  bool get isDefault => sale == SaleFilter.all && activeCount == 0;

  /// Number of settings changed in the filter sheet (sort, location, price,
  /// in stock), for the badge on the Filters button. The On sale /
  /// Pre-order chip is not counted because the chip row already shows it.
  int get activeCount {
    int count = 0;
    if (sort != BrowseSort.recommended) count++;
    if (province != null || city != null) count++;
    if (minPrice != null || maxPrice != null) count++;
    if (inStockOnly) count++;
    if (minKg != null) count++;
    if (category != null) count++;
    if (freshOnly) count++;
    if (harvestFrom != null || harvestTo != null) count++;
    return count;
  }

  /// A copy with some values changed. For the nullable values (province,
  /// city, minPrice, maxPrice) pass null to clear them; leave them out to
  /// keep them.
  BrowseFilters copyWith({
    SaleFilter? sale,
    BrowseSort? sort,
    Object? province = _keep,
    Object? city = _keep,
    Object? minPrice = _keep,
    Object? maxPrice = _keep,
    bool? inStockOnly,
    Object? minKg = _keep,
    Object? category = _keep,
    bool? freshOnly,
    Object? harvestFrom = _keep,
    Object? harvestTo = _keep,
  }) {
    return BrowseFilters(
      sale: sale ?? this.sale,
      sort: sort ?? this.sort,
      province: identical(province, _keep) ? this.province : province as String?,
      city: identical(city, _keep) ? this.city : city as String?,
      minPrice: identical(minPrice, _keep) ? this.minPrice : (minPrice as num?)?.toDouble(),
      maxPrice: identical(maxPrice, _keep) ? this.maxPrice : (maxPrice as num?)?.toDouble(),
      inStockOnly: inStockOnly ?? this.inStockOnly,
      minKg: identical(minKg, _keep) ? this.minKg : (minKg as num?)?.toDouble(),
      category: identical(category, _keep) ? this.category : category as String?,
      freshOnly: freshOnly ?? this.freshOnly,
      harvestFrom: identical(harvestFrom, _keep) ? this.harvestFrom : harvestFrom as DateTime?,
      harvestTo: identical(harvestTo, _keep) ? this.harvestTo : harvestTo as DateTime?,
    );
  }

  /// Search words first, then the filters, then the sort. Returns a new
  /// list; [all] is never changed.
  List<CropData> apply(List<CropData> all, {String query = '', DateTime? now}) {
    final List<String> words = _queryWords(query);
    final List<CropData> result =
        all.where((CropData crop) => _matches(crop, words, now: now)).toList();
    _sortList(result, now: now);
    return result;
  }

  /// How many listings would show with [bucket] picked, keeping the other
  /// filters (used for the chip counts).
  int countFor(SaleFilter bucket, List<CropData> all, {String query = '', DateTime? now}) {
    final BrowseFilters withBucket = copyWith(sale: bucket);
    final List<String> words = _queryWords(query);
    return all.where((CropData crop) => withBucket._matches(crop, words, now: now)).length;
  }

  bool _matches(CropData crop, List<String> words, {DateTime? now}) {
    // Every search word must appear somewhere in the listing's text.
    if (words.isNotEmpty) {
      final String text = crop.buyerSearchText;
      if (!words.every(text.contains)) return false;
    }

    if (sale != SaleFilter.all) {
      final SaleStatus status = SaleStatusResolver.of(crop, now: now);
      if (sale == SaleFilter.onSale && status != SaleStatus.onSale) return false;
      if (sale == SaleFilter.preOrder && status != SaleStatus.preOrder) return false;
      if (sale == SaleFilter.thisWeek && !_harvestsThisWeek(crop, status, now)) return false;
    }

    final String? pickedProvince = province;
    final String? pickedCity = city;
    if (pickedProvince != null || pickedCity != null) {
      final ListingPlace place = ListingPlace.of(crop);
      if (pickedProvince != null && !_sameText(place.province, pickedProvince)) return false;
      if (pickedCity != null && !_sameText(place.city, pickedCity)) return false;
    }

    if (minPrice != null && crop.price < minPrice!) return false;
    if (maxPrice != null && crop.price > maxPrice!) return false;

    if (inStockOnly && !isOrderable(crop)) return false;
    final double? pickedMinKg = minKg;
    if (pickedMinKg != null && orderableKg(crop) < pickedMinKg) return false;
    if (category != null && crop.category != category) return false;
    if (freshOnly && crop.freshness?.level != 'fresh') return false;
    if (harvestFrom != null || harvestTo != null) {
      if (!crop.isPreorder || !crop.hasHarvestDate) return false;
      final start = DateUtils.dateOnly(crop.harvestDate);
      final end = DateUtils.dateOnly(crop.harvestEndDate ?? crop.harvestDate);
      if (harvestFrom != null && end.isBefore(harvestFrom!)) return false;
      if (harvestTo != null && start.isAfter(harvestTo!)) return false;
    }
    return true;
  }

  void _sortList(List<CropData> list, {DateTime? now}) {
    if (sort == BrowseSort.recommended) return; // keep the server order

    // Dart's sort is not stable, so ties fall back to the server order.
    final Map<CropData, int> serverOrder = <CropData, int>{
      for (int i = 0; i < list.length; i++) list[i]: i,
    };
    int compare(CropData a, CropData b) {
      int result;
      switch (sort) {
        case BrowseSort.recommended:
          result = 0;
        case BrowseSort.lowestPrice:
          result = a.price.compareTo(b.price);
        case BrowseSort.mostStock:
          result = orderableKg(b).compareTo(orderableKg(a));
        case BrowseSort.soonestHarvest:
          // On sale (ready now) before Pre-order; then dated listings
          // (earliest harvest first), undated last.
          result = _saleRank(a, now).compareTo(_saleRank(b, now));
          if (result != 0) break;
          if (a.hasHarvestDate && b.hasHarvestDate) {
            result = a.harvestDate.compareTo(b.harvestDate);
          } else if (a.hasHarvestDate != b.hasHarvestDate) {
            result = a.hasHarvestDate ? -1 : 1;
          }
      }
      return result != 0 ? result : serverOrder[a]!.compareTo(serverOrder[b]!);
    }

    list.sort(compare);
  }

  /// A Pre-order whose expected harvest is today or within the next 7 days.
  static bool _harvestsThisWeek(CropData crop, SaleStatus status, DateTime? now) {
    if (status != SaleStatus.preOrder) return false;
    final DateTime? harvest = SaleStatusResolver.expectedHarvest(crop, now: now);
    if (harvest == null) return false;
    final DateTime today = DateUtils.dateOnly(now ?? DateTime.now());
    final int days = DateUtils.dateOnly(harvest).difference(today).inDays;
    return days >= 0 && days <= 7;
  }

  /// 0 for On sale, 1 for Pre-order (for the "Soonest harvest" sort).
  static int _saleRank(CropData crop, DateTime? now) =>
      SaleStatusResolver.of(crop, now: now) == SaleStatus.onSale ? 0 : 1;

  @override
  bool operator ==(Object other) =>
      other is BrowseFilters &&
      other.sale == sale &&
      other.sort == sort &&
      other.province == province &&
      other.city == city &&
      other.minPrice == minPrice &&
      other.maxPrice == maxPrice &&
      other.inStockOnly == inStockOnly &&
      other.minKg == minKg &&
      other.category == category &&
      other.freshOnly == freshOnly &&
      other.harvestFrom == harvestFrom &&
      other.harvestTo == harvestTo;

  @override
  int get hashCode => Object.hash(sale, sort, province, city, minPrice, maxPrice, inStockOnly, minKg, category, freshOnly, harvestFrom, harvestTo);
}

/// Marker for "argument not given" in [BrowseFilters.copyWith].
const Object _keep = Object();

List<String> _queryWords(String query) => query
    .toLowerCase()
    .split(RegExp(r'\s+'))
    .where((String word) => word.isNotEmpty)
    .toList();

bool _sameText(String? a, String b) => a != null && a.toLowerCase() == b.toLowerCase();

/// Ids of the cheapest listing(s) of each crop type, counting only listings
/// that can be ordered and have a price. A crop type needs at least 2 such
/// listings and at least 2 different prices (when everyone asks the same,
/// none is a better deal); ties for the lowest price all count.
Set<String> bestPriceListingIds(List<CropData> listings) {
  final Map<String, List<CropData>> byType = <String, List<CropData>>{};
  for (final CropData crop in listings) {
    if (!isOrderable(crop) || crop.price <= 0) continue;
    final String key = crop.buyerTitle.toLowerCase();
    byType.putIfAbsent(key, () => <CropData>[]).add(crop);
  }

  final Set<String> ids = <String>{};
  for (final List<CropData> group in byType.values) {
    if (group.length < 2) continue;
    final double cheapest =
        group.map((CropData crop) => crop.price).reduce((double a, double b) => a < b ? a : b);
    final double dearest =
        group.map((CropData crop) => crop.price).reduce((double a, double b) => a > b ? a : b);
    if (dearest - cheapest < 0.005) continue;
    for (final CropData crop in group) {
      // Prices are in pesos with centavos, so half a centavo counts as equal.
      if ((crop.price - cheapest).abs() < 0.005) ids.add(crop.listingId!);
    }
  }
  return ids;
}

/// Small green "Best price" pill, e.g. on a listing photo.
class BestPriceBadge extends StatelessWidget {
  const BestPriceBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: BuyerColors.verified,
        borderRadius: BorderRadius.circular(20),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.local_offer, size: 12, color: Colors.white),
          SizedBox(width: 4),
          Flexible(
            child: TrText(
              'Best price',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}

/// Chip row under the search box: All / On sale / Pre-order (with counts)
/// and a Filters button that opens [showBrowseFilterSheet].
class BrowseControls extends StatelessWidget {
  const BrowseControls({
    super.key,
    required this.filters,
    required this.listings,
    required this.onChanged,
    this.query = '',
    this.enabled = true,
  });

  final BrowseFilters filters;

  /// All loaded listings (not yet filtered).
  final List<CropData> listings;
  final ValueChanged<BrowseFilters> onChanged;

  /// The search text, so the counts match what the grid shows.
  final String query;

  /// False while the listings load: the chips show no counts and can't be tapped.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: Colors.grey[200]!)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  for (final SaleFilter bucket in SaleFilter.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _bucketChip(bucket),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: _FiltersButton(
              activeCount: filters.activeCount,
              onPressed: enabled ? () => _openSheet(context) : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _bucketChip(SaleFilter bucket) {
    final bool selected = filters.sale == bucket;
    final String label =
        enabled ? '${bucket.label} (${filters.countFor(bucket, listings, query: query)})' : bucket.label;
    return ChoiceChip(
      label: TrText(label, maxLines: 1),
      selected: selected,
      onSelected: enabled ? (_) => onChanged(filters.copyWith(sale: bucket)) : null,
      avatar: _bucketIcon(bucket, selected),
      selectedColor: BuyerColors.orange,
      backgroundColor: AppColors.pale(Colors.grey.shade100),
      showCheckmark: false,
      labelStyle: TextStyle(
        color: selected ? Colors.white : AppColors.text,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    );
  }

  Widget? _bucketIcon(SaleFilter bucket, bool selected) {
    // The same icons as the On sale / Pre-order badges on the cards.
    final IconData? icon = switch (bucket) {
      SaleFilter.all => null,
      SaleFilter.onSale => Icons.check_circle,
      SaleFilter.thisWeek => Icons.event_available,
      SaleFilter.preOrder => Icons.schedule,
    };
    if (icon == null) return null;
    return Icon(icon, size: 16, color: selected ? Colors.white : BuyerColors.orange);
  }

  Future<void> _openSheet(BuildContext context) async {
    final BrowseFilters? result =
        await showBrowseFilterSheet(context, current: filters, listings: listings, query: query);
    if (result != null && result != filters) onChanged(result);
  }
}

/// "Filters" button with a badge for the number of active filters.
class _FiltersButton extends StatelessWidget {
  const _FiltersButton({required this.activeCount, required this.onPressed});

  final int activeCount;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final bool active = activeCount > 0;
    // With large text the word "Filters" would squeeze the chips, so the
    // button shows only its icon (the tooltip still says "Filters").
    final bool largeText = MediaQuery.textScalerOf(context).scale(10) > 13;
    return Tooltip(
      message: 'Filters',
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: BuyerColors.orange,
          backgroundColor: active ? BuyerColors.cream : null,
          side: BorderSide(color: active ? BuyerColors.orange : Colors.grey[300]!),
          padding: EdgeInsets.symmetric(horizontal: largeText ? 8 : 12, vertical: 8),
          minimumSize: const Size(0, 36),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        ),
        child: _content(active, largeText),
      ),
    );
  }

  Widget _content(bool active, bool largeText) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.tune, size: 18),
        if (!largeText) ...[
          const SizedBox(width: 6),
          const TrText('Filters', maxLines: 1, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ],
        if (active) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: BuyerColors.orange,
              borderRadius: BorderRadius.circular(10),
            ),
            child: TrText(
              '$activeCount',
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ],
    );
  }
}

/// Opens the Filter & sort sheet. Returns the new filters, or null when the
/// buyer closes the sheet without pressing "Show results".
Future<BrowseFilters?> showBrowseFilterSheet(
  BuildContext context, {
  required BrowseFilters current,
  required List<CropData> listings,
  String query = '',
}) {
  return showModalBottomSheet<BrowseFilters>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (BuildContext sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.4,
      maxChildSize: 1,
      builder: (BuildContext context, ScrollController scrollController) => _BrowseFilterSheet(
        current: current,
        listings: listings,
        query: query,
        scrollController: scrollController,
      ),
    ),
  );
}

class _BrowseFilterSheet extends StatefulWidget {
  const _BrowseFilterSheet({
    required this.current,
    required this.listings,
    required this.query,
    required this.scrollController,
  });

  final BrowseFilters current;
  final List<CropData> listings;
  final String query;
  final ScrollController scrollController;

  @override
  State<_BrowseFilterSheet> createState() => _BrowseFilterSheetState();
}

class _BrowseFilterSheetState extends State<_BrowseFilterSheet> {
  late BrowseFilters _draft = widget.current;
  late final TextEditingController _minController =
      TextEditingController(text: _plainPrice(widget.current.minPrice));
  late final TextEditingController _maxController =
      TextEditingController(text: _plainPrice(widget.current.maxPrice));
  late final TextEditingController _minKgController =
      TextEditingController(text: _plainPrice(widget.current.minKg));

  /// Bumped on Reset so the dropdowns rebuild with their new values.
  int _resetCount = 0;

  /// Produce Categories of the listings (key -> name as Staff keep it).
  Map<String, String> get _categories {
    // Staff's list when loaded (names as Staff keep them), else the
    // categories the listings carry.
    final out = <String, String>{...CropService.produceCategories};
    for (final c in widget.listings) {
      final key = c.category;
      if (key != null) out[key] = c.categoryName ?? key;
    }
    final keys = out.keys.toList()..sort((a, b) => out[a]!.compareTo(out[b]!));
    return {for (final k in keys) k: out[k]!};
  }

  @override
  void dispose() {
    _minController.dispose();
    _maxController.dispose();
    _minKgController.dispose();
    super.dispose();
  }

  static String _plainPrice(double? value) {
    if (value == null) return '';
    return value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toString();
  }

  /// Error under the price fields, or null when the range is fine.
  String? get _priceError {
    final double? min = _draft.minPrice;
    final double? max = _draft.maxPrice;
    if (min != null && max != null && min > max) {
      return 'Minimum price can\'t be more than the maximum.';
    }
    return null;
  }

  void _reset() {
    setState(() {
      // Keep the On sale / Pre-order chip; reset everything this sheet controls.
      _draft = BrowseFilters(sale: _draft.sale);
      _minController.clear();
      _maxController.clear();
      _minKgController.clear();
      _resetCount++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final int resultCount = _priceError == null
        ? _draft.apply(widget.listings, query: widget.query).length
        : 0;

    return Column(
      children: [
        _buildHeader(context),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            controller: widget.scrollController,
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              const _SectionTitle('Sort by'),
              _buildSort(),
              const Divider(height: 24),
              if (_categories.isNotEmpty) ...[
                const _SectionTitle('Category'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const TrText('All'),
                        selected: _draft.category == null,
                        selectedColor: BuyerColors.cream,
                        onSelected: (_) => setState(() => _draft = _draft.copyWith(category: null)),
                      ),
                      for (final c in _categories.entries)
                        ChoiceChip(
                          label: TrText(c.value),
                          selected: _draft.category == c.key,
                          selectedColor: BuyerColors.cream,
                          onSelected: (_) => setState(() => _draft = _draft.copyWith(category: c.key)),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 24),
              ],
              const _SectionTitle('Location'),
              _buildLocation(),
              const Divider(height: 24),
              const _SectionTitle('Price per kg'),
              _buildPrice(),
              const Divider(height: 24),
              const _SectionTitle('Minimum available volume (kg)'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _priceField(
                  controller: _minKgController,
                  hint: 'e.g. 500',
                  prefixText: null,
                  suffixText: 'kg',
                  onChanged: (String text) => setState(() {
                    final double? kg = DecimalInput.parse(text);
                    _draft = _draft.copyWith(minKg: (kg != null && kg > 0) ? kg : null);
                  }),
                ),
              ),
              const Divider(height: 24),
              SwitchListTile(
                value: _draft.inStockOnly,
                onChanged: (bool value) => setState(() => _draft = _draft.copyWith(inStockOnly: value)),
                activeThumbColor: BuyerColors.orange,
                activeTrackColor: BuyerColors.creamBorder,
                title: const TrText('In stock only', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const TrText('Hide listings that are sold out or have no stock set.'),
              ),
              ListTile(
                title: const TrText('Pre-order harvest dates', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(_draft.harvestFrom == null
                    ? context.tr('Any. Choose dates to see pre-orders harvested then.')
                    : '${MaterialLocalizations.of(context).formatMediumDate(_draft.harvestFrom!)} – '
                        '${MaterialLocalizations.of(context).formatMediumDate(_draft.harvestTo ?? _draft.harvestFrom!)}'),
                trailing: _draft.harvestFrom == null
                    ? const Icon(Icons.date_range, color: BuyerColors.orange)
                    : IconButton(
                        tooltip: context.tr('Any date'),
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => _draft = _draft.copyWith(harvestFrom: null, harvestTo: null)),
                      ),
                onTap: () async {
                  final now = DateUtils.dateOnly(DateTime.now());
                  final range = await showDateRangePicker(
                    context: context,
                    firstDate: now,
                    lastDate: DateTime(now.year + 1, now.month, now.day),
                  );
                  if (range != null) {
                    setState(() => _draft = _draft.copyWith(harvestFrom: range.start, harvestTo: range.end));
                  }
                },
              ),
              SwitchListTile(
                value: _draft.freshOnly,
                onChanged: (bool value) => setState(() => _draft = _draft.copyWith(freshOnly: value)),
                activeThumbColor: BuyerColors.orange,
                activeTrackColor: BuyerColors.creamBorder,
                title: const TrText('Fresh harvests only', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const TrText('Estimated from the harvest day and shelf life, not proof of quality.'),
              ),
            ],
          ),
        ),
        _buildButtons(resultCount),
      ],
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
      child: Column(
        children: [
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: Colors.grey[300],
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Row(
            children: [
              const Expanded(
                child: TrText(
                  'Filter & sort',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSort() {
    return RadioGroup<BrowseSort>(
      groupValue: _draft.sort,
      onChanged: (BrowseSort? value) {
        if (value != null) setState(() => _draft = _draft.copyWith(sort: value));
      },
      child: Column(
        children: [
          for (final BrowseSort sort in BrowseSort.values)
            RadioListTile<BrowseSort>(
              value: sort,
              activeColor: BuyerColors.orange,
              dense: true,
              title: TrText(sort.label, style: const TextStyle(fontSize: 14)),
              subtitle: TrText(sort.hint),
            ),
        ],
      ),
    );
  }

  Widget _buildLocation() {
    // Provinces and cities found in the listings, keeping the first spelling.
    final Map<String, String> provinces = <String, String>{};
    final Map<String, String> cities = <String, String>{};
    for (final CropData crop in widget.listings) {
      final ListingPlace place = ListingPlace.of(crop);
      if (place.province != null) provinces.putIfAbsent(place.province!.toLowerCase(), () => place.province!);
      final bool inProvince = _draft.province == null || _sameText(place.province, _draft.province!);
      if (place.city != null && inProvince) cities.putIfAbsent(place.city!.toLowerCase(), () => place.city!);
    }
    // Keep a picked place listed even if the latest listings no longer have it.
    final String? pickedProvince = _draft.province;
    final String? pickedCity = _draft.city;
    if (pickedProvince != null) provinces.putIfAbsent(pickedProvince.toLowerCase(), () => pickedProvince);
    if (pickedCity != null) cities.putIfAbsent(pickedCity.toLowerCase(), () => pickedCity);

    if (provinces.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _dropdown(label: 'Province', anyLabel: 'Any province', options: const <String>[], value: null, onChanged: null),
            const SizedBox(height: 10),
            _dropdown(label: 'City', anyLabel: 'Any city', options: const <String>[], value: null, onChanged: null),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 16, color: AppColors.ink(Colors.grey.shade600)),
                const SizedBox(width: 6),
                Expanded(
                  child: TrText(
                    'Farm locations will show here once farmers share them.',
                    style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final List<String> provinceOptions = provinces.values.toList()..sort();
    final List<String> cityOptions = cities.values.toList()..sort();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _dropdown(
            label: 'Province',
            anyLabel: 'Any province',
            options: provinceOptions,
            value: _matchOption(provinceOptions, _draft.province),
            // A new province clears the city, since it may not be in it.
            onChanged: (String? value) =>
                setState(() => _draft = _draft.copyWith(province: value, city: null)),
          ),
          const SizedBox(height: 10),
          _dropdown(
            label: 'City',
            anyLabel: 'Any city',
            options: cityOptions,
            value: _matchOption(cityOptions, _draft.city),
            onChanged: cityOptions.isEmpty
                ? null
                : (String? value) => setState(() => _draft = _draft.copyWith(city: value)),
          ),
        ],
      ),
    );
  }

  /// The option spelled like [value] (ignoring case), or null.
  static String? _matchOption(List<String> options, String? value) {
    if (value == null) return null;
    for (final String option in options) {
      if (option.toLowerCase() == value.toLowerCase()) return option;
    }
    return null;
  }

  /// A dropdown whose first item ("Any ...") means no filter. A null
  /// [onChanged] shows it disabled.
  Widget _dropdown({
    required String label,
    required String anyLabel,
    required List<String> options,
    required String? value,
    required ValueChanged<String?>? onChanged,
  }) {
    // initialValue only applies on first build, so the key makes a fresh
    // field whenever the value changes (e.g. Reset, or a new province).
    return DropdownButtonFormField<String>(
      key: ValueKey<String>('$label|${value ?? ''}|$_resetCount|${options.length}'),
      initialValue: value ?? '',
      isExpanded: true,
      disabledHint: TrText(anyLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
      items: [
        DropdownMenuItem<String>(
          value: '',
          child: TrText(anyLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        for (final String option in options)
          DropdownMenuItem<String>(
            value: option,
            child: TrText(option, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged == null
          ? null
          : (String? picked) => onChanged((picked == null || picked.isEmpty) ? null : picked),
    );
  }

  Widget _buildPrice() {
    final String? error = _priceError;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _priceField(
                  controller: _minController,
                  hint: 'Min',
                  onChanged: (String text) =>
                      setState(() => _draft = _draft.copyWith(minPrice: DecimalInput.parse(text))),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: TrText('–'),
              ),
              Expanded(
                child: _priceField(
                  controller: _maxController,
                  hint: 'Max',
                  onChanged: (String text) =>
                      setState(() => _draft = _draft.copyWith(maxPrice: DecimalInput.parse(text))),
                ),
              ),
            ],
          ),
          if (error != null) ...[
            const SizedBox(height: 6),
            TrText(error, style: TextStyle(color: Colors.red[700], fontSize: 12.5)),
          ],
        ],
      ),
    );
  }

  Widget _priceField({
    required TextEditingController controller,
    required String hint,
    required ValueChanged<String> onChanged,
    String? prefixText = '₱ ',
    String? suffixText,
  }) {
    return TextField(
      controller: controller,
      keyboardType: DecimalInput.keyboard,
      inputFormatters: [DecimalInput.formatter(decimals: 2)],
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: hint,
        prefixText: prefixText,
        suffixText: suffixText,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: BuyerColors.orange, width: 2),
        ),
      ),
    );
  }

  Widget _buildButtons(int resultCount) {
    final bool valid = _priceError == null;
    final String showLabel = !valid
        ? 'Fix the price range'
        : (resultCount == 1 ? 'Show 1 result' : 'Show $resultCount results');
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: Colors.grey[200]!)),
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _reset,
              style: OutlinedButton.styleFrom(
                foregroundColor: BuyerColors.orange,
                side: const BorderSide(color: BuyerColors.orange),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              ),
              child: const TrText('Reset', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: ElevatedButton(
              onPressed: valid ? () => Navigator.pop(context, _draft) : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: BuyerColors.orange,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              ),
              child: TrText(
                showLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
      child: TrText(
        text,
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.text),
      ),
    );
  }
}
