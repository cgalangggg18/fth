import 'package:flutter/material.dart';

import '../../models/farmer_listing_model.dart';
import '../../services/farmer_service.dart';
import '../../utils/crop_icons.dart';
import 'crop_calendar_editor.dart';
import 'crop_sheet_common.dart';
import 'crop_stage_photos_section.dart';
import 'listing_pricing_section.dart';

/// Management sheet for one of the farmer's listings, opened from Home with
/// `showModalBottomSheet(isScrollControlled: true)`. Tabs: overview (price,
/// stock, visibility), crop calendar, pricing & expenses, growth photos.
class FarmerCropDetailSheet extends StatefulWidget {
  final FarmerListingModel listing;
  final VoidCallback onRefreshNeeded;

  const FarmerCropDetailSheet({
    super.key,
    required this.listing,
    required this.onRefreshNeeded,
  });

  @override
  State<FarmerCropDetailSheet> createState() => _FarmerCropDetailSheetState();
}

class _FarmerCropDetailSheetState extends State<FarmerCropDetailSheet> {
  // Snackbars go to this sheet's own messenger; the Home scaffold's would be
  // hidden behind the sheet.
  final GlobalKey<ScaffoldMessengerState> _messengerKey = GlobalKey<ScaffoldMessengerState>();

  late FarmerListingModel _listing;

  bool _refreshing = true;
  String? _refreshError;

  /// Bumped on every successful write so a refresh that started earlier
  /// can't overwrite newer values with a stale copy.
  int _writeCount = 0;

  bool _togglingActive = false;

  /// Bumped when the calendar is saved so the pricing tab re-reads pricing.
  int _pricingRevision = 0;

  @override
  void initState() {
    super.initState();
    _listing = widget.listing;
    _refreshListing();
  }

  void _snack(String message, {bool error = false}) {
    final messenger = _messengerKey.currentState;
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red.shade700 : kSheetGreenDark,
        behavior: SnackBarBehavior.floating,
      ));
  }

  /// Reloads this listing from the server (there is no detail GET, so the
  /// farmer's listing list is read and this id picked out).
  Future<void> _refreshListing() async {
    if (!_refreshing) {
      setState(() {
        _refreshing = true;
        _refreshError = null;
      });
    }
    final writesAtStart = _writeCount;
    // The Result variant returns this call's own error; the shared
    // lastListingsError can be overwritten by Home's parallel reload.
    final result = await FarmerService().fetchFarmerListingsResult(limit: 100);
    final page = result.page;
    final serviceError = result.error;
    if (!mounted) return;

    FarmerListingModel? fresh;
    for (final item in page.results) {
      if (item.listingId == _listing.listingId) {
        fresh = item;
        break;
      }
    }

    setState(() {
      _refreshing = false;
      if (fresh != null) {
        _refreshError = null;
        if (_writeCount == writesAtStart) {
          // The list endpoint carries no stage photos; keep any we were given.
          _listing = fresh.stagePhotos.isEmpty && _listing.stagePhotos.isNotEmpty
              ? fresh.copyWith(stagePhotos: _listing.stagePhotos)
              : fresh;
        }
      } else {
        _refreshError = serviceError ?? 'This listing was not found in your listings on the server. It may have been removed.';
      }
    });
  }

  Future<void> _toggleVisibility(bool value) async {
    if (_togglingActive) return;
    final previous = _listing.isActive;
    setState(() {
      _togglingActive = true;
      _listing = _listing.copyWith(isActive: value);
    });

    final result = await sheetUpdateListing(_listing.listingId, isActive: value);
    if (!mounted) return;

    setState(() {
      _togglingActive = false;
      if (result.success) {
        _writeCount++;
        _listing = _listing.copyWith(isActive: value);
      } else {
        _listing = _listing.copyWith(isActive: previous);
      }
    });

    if (result.success) {
      widget.onRefreshNeeded();
      _snack(value ? 'Listing is now visible to buyers.' : 'Listing is now hidden from buyers.');
    } else {
      _snack('Visibility not changed. ${result.message}', error: true);
    }
  }

  Future<void> _openEditForm() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _ListingEditSheet(listing: _listing, onSaved: _onListingEdited),
    );
  }

  /// Runs even if the edit sheet was swiped away while saving.
  void _onListingEdited(_ListingEdits edits) {
    if (!mounted) return;
    final batch = edits.batchNumber;
    setState(() {
      _writeCount++;
      // Apply only the fields that were sent; the others (e.g. stock after an
      // order) may have been refreshed while the form was open.
      _listing = _listing.copyWith(
        title: edits.title,
        pricePerKg: edits.pricePerKg,
        availableStockKg: edits.availableStockKg,
        batchNumber: (batch == null || batch.isEmpty) ? null : batch,
        clearBatchNumber: batch != null && batch.isEmpty,
      );
    });
    widget.onRefreshNeeded();
    _snack('Listing updated.');
  }

  /// Used by the pricing tab's "Use suggested price".
  Future<SheetOpResult> _applyPrice(double newPrice) async {
    final result = await sheetUpdateListing(_listing.listingId, pricePerKg: newPrice);
    if (result.success && mounted) {
      setState(() {
        _writeCount++;
        _listing = _listing.copyWith(pricePerKg: newPrice);
      });
      widget.onRefreshNeeded();
    }
    return result;
  }

  void _onCalendarSaved(Object _) {
    if (!mounted) return;
    setState(() => _pricingRevision++);
    widget.onRefreshNeeded();
  }

  // --- UI --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.92;
    return SizedBox(
      height: height,
      child: ScaffoldMessenger(
        key: _messengerKey,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: DefaultTabController(
            length: 4,
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
                ),
                _buildHeader(),
                const TabBar(
                  labelColor: kSheetGreenDark,
                  unselectedLabelColor: Colors.grey,
                  indicatorColor: kSheetGreen,
                  labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                  unselectedLabelStyle: TextStyle(fontSize: 13),
                  labelPadding: EdgeInsets.symmetric(horizontal: 4),
                  tabs: [
                    Tab(text: 'Overview'),
                    Tab(text: 'Calendar'),
                    Tab(text: 'Pricing'),
                    Tab(text: 'Photos'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _KeepAlive(child: Builder(builder: _buildOverview)),
                      _KeepAlive(
                        child: CropCalendarEditor(
                          listingId: _listing.listingId,
                          onSaved: _onCalendarSaved,
                        ),
                      ),
                      _KeepAlive(
                        child: ListingPricingSection(
                          listingId: _listing.listingId,
                          currentPricePerKg: _listing.pricePerKg,
                          availableStockKg: _listing.availableStockKg,
                          revision: _pricingRevision,
                          onApplyPrice: _applyPrice,
                          onChanged: widget.onRefreshNeeded,
                        ),
                      ),
                      _KeepAlive(
                        child: CropStagePhotosSection(
                          key: ValueKey('photos-${_listing.cropId}'),
                          cropId: _listing.cropId,
                          initialPhotos: _listing.stagePhotos,
                          onChanged: widget.onRefreshNeeded,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final subtitle = [
      if (_listing.cropName.trim().isNotEmpty && _listing.cropName != _listing.title) _listing.cropName,
      (_listing.batchNumber == null || _listing.batchNumber!.trim().isEmpty) ? 'No batch number' : _listing.batchNumber!,
    ].join(' • ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
      child: Row(
        children: [
          _ListingThumbnail(imageUrl: _listing.imageUrl, emoji: CropIcons.cropEmojiFor(_listing.cropName)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _listing.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: Colors.black87),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }

  Widget _buildOverview(BuildContext tabContext) {
    final listing = _listing;
    final soldOut = listing.isSoldOut;

    return RefreshIndicator(
      color: kSheetGreen,
      onRefresh: _refreshListing,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          if (_refreshing) ...[
            const LinearProgressIndicator(color: kSheetGreen, minHeight: 2),
            const SizedBox(height: 6),
            Text('Checking for the latest details…', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
            const SizedBox(height: 10),
          ],
          if (_refreshError != null) ...[
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.amber.shade200),
              ),
              child: Row(
                children: [
                  Icon(Icons.sync_problem, color: Colors.amber.shade900, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Couldn\'t refresh this listing. $_refreshError\nShowing the details from your Home list.',
                      style: TextStyle(fontSize: 12, color: Colors.amber.shade900),
                    ),
                  ),
                  TextButton(onPressed: _refreshing ? null : _refreshListing, child: const Text('Retry')),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          Row(
            children: [
              Expanded(
                child: _statCard(
                  label: 'PRICE PER KG',
                  value: formatPeso(listing.pricePerKg),
                  color: kSheetGreenDark,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _statCard(
                  label: 'AVAILABLE STOCK',
                  value: formatKg(listing.availableStockKg),
                  color: soldOut ? Colors.red.shade700 : Colors.black87,
                  badge: soldOut ? 'Sold out' : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFFAFAFA),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: SwitchListTile(
              activeThumbColor: kSheetGreen,
              title: const Text('Visible to buyers', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
              subtitle: Text(
                _togglingActive
                    ? 'Saving…'
                    : (listing.isActive
                        ? 'Buyers can find this listing in the marketplace.'
                        : 'Hidden from the buyer marketplace.'),
                style: const TextStyle(fontSize: 12),
              ),
              secondary: _togglingActive
                  ? const ButtonSpinner(color: kSheetGreen)
                  : Icon(listing.isActive ? Icons.visibility : Icons.visibility_off,
                      color: listing.isActive ? kSheetGreen : Colors.grey),
              value: listing.isActive,
              onChanged: _togglingActive ? null : _toggleVisibility,
            ),
          ),
          const SizedBox(height: 14),
          SheetCard(
            child: Column(
              children: [
                _detailRow('Listing title', listing.title),
                _detailRow('Crop', listing.cropName),
                _detailRow(
                  'Batch number',
                  (listing.batchNumber == null || listing.batchNumber!.trim().isEmpty) ? 'Not set' : listing.batchNumber!,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: _togglingActive ? null : _openEditForm,
              style: ElevatedButton.styleFrom(
                backgroundColor: kSheetGreen,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit price, stock & batch', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
          const SizedBox(height: 22),
          const SheetSectionTitle('Manage this crop'),
          const SizedBox(height: 8),
          _navTile(tabContext, 1, Icons.event_note_outlined, 'Crop calendar',
              'Planting and harvest dates decide whether buyers see Ready, Growing or Upcoming.'),
          _navTile(tabContext, 2, Icons.request_quote_outlined, 'Pricing & expenses',
              'Record costs, set your markup and get a suggested price.'),
          _navTile(tabContext, 3, Icons.photo_library_outlined, 'Growth photos',
              'Show buyers each stage of the crop.'),
        ],
      ),
    );
  }

  Widget _statCard({required String label, required String value, required Color color, String? badge}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSheetGreenLight,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.black54)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: color)),
          ),
          if (badge != null) ...[
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.red.shade100,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(badge, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.red.shade700)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label, style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: value == 'Not set' ? Colors.grey.shade500 : Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _navTile(BuildContext tabContext, int tabIndex, IconData icon, String title, String subtitle) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: ListTile(
        leading: CircleAvatar(backgroundColor: kSheetGreenLight, child: Icon(icon, color: kSheetGreenDark)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => DefaultTabController.of(tabContext).animateTo(tabIndex),
      ),
    );
  }
}

/// Keeps a tab's state (loaded data, unsaved edits) while other tabs show.
class _KeepAlive extends StatefulWidget {
  final Widget child;
  const _KeepAlive({required this.child});

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _ListingThumbnail extends StatelessWidget {
  final String? imageUrl;
  final String emoji;

  const _ListingThumbnail({required this.imageUrl, required this.emoji});

  @override
  Widget build(BuildContext context) {
    final url = resolveMediaUrl(imageUrl);
    final fallback = Container(
      color: kSheetGreenLight,
      alignment: Alignment.center,
      child: Text(emoji, style: const TextStyle(fontSize: 30)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 58,
        height: 58,
        child: url == null
            ? fallback
            : Image.network(url, fit: BoxFit.cover, errorBuilder: (context, error, stack) => fallback),
      ),
    );
  }
}

/// Fields a successful edit PATCH sent. Null means "not changed"; an empty
/// [batchNumber] means the batch number was cleared.
typedef _ListingEdits = ({String? title, double? pricePerKg, double? availableStockKg, String? batchNumber});

/// Edit title, price, stock and batch. Stays open with a spinner until the
/// PATCH finishes; on failure it shows the reason and keeps the input.
class _ListingEditSheet extends StatefulWidget {
  final FarmerListingModel listing;
  final ValueChanged<_ListingEdits> onSaved;

  const _ListingEditSheet({required this.listing, required this.onSaved});

  @override
  State<_ListingEditSheet> createState() => _ListingEditSheetState();
}

class _ListingEditSheetState extends State<_ListingEditSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleCtrl = TextEditingController(text: widget.listing.title);
  late final TextEditingController _priceCtrl =
      TextEditingController(text: widget.listing.pricePerKg.toStringAsFixed(2));
  late final TextEditingController _stockCtrl = TextEditingController(text: _plainNumber(widget.listing.availableStockKg));
  late final TextEditingController _batchCtrl = TextEditingController(text: widget.listing.batchNumber ?? '');

  bool _saving = false;
  String? _serverError;

  static String _plainNumber(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  @override
  void dispose() {
    _titleCtrl.dispose();
    _priceCtrl.dispose();
    _stockCtrl.dispose();
    _batchCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final before = widget.listing;
    final title = _titleCtrl.text.trim();
    final price = double.parse(parseAmount(_priceCtrl.text)!.toStringAsFixed(2));
    final stock = double.parse(parseAmount(_stockCtrl.text)!.toStringAsFixed(2));
    final batch = _batchCtrl.text.trim();

    final titleChanged = title != before.title;
    final priceChanged = price.toStringAsFixed(2) != before.pricePerKg.toStringAsFixed(2);
    final stockChanged = stock.toStringAsFixed(2) != before.availableStockKg.toStringAsFixed(2);
    final batchChanged = batch != (before.batchNumber ?? '').trim();

    if (!titleChanged && !priceChanged && !stockChanged && !batchChanged) {
      Navigator.pop(context);
      return;
    }

    setState(() {
      _saving = true;
      _serverError = null;
    });

    final result = await sheetUpdateListing(
      before.listingId,
      title: titleChanged ? title : null,
      pricePerKg: priceChanged ? price : null,
      availableStockKg: stockChanged ? stock : null,
      batchNumber: batchChanged ? batch : null,
    );

    if (result.success) {
      // Report the save even if this sheet was swiped away meanwhile.
      widget.onSaved((
        title: titleChanged ? title : null,
        pricePerKg: priceChanged ? price : null,
        availableStockKg: stockChanged ? stock : null,
        batchNumber: batchChanged ? batch : null,
      ));
    }
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _saving = false;
      _serverError = result.message;
    });
  }

  InputDecoration _decoration(String label, {String? prefix, String? suffix, String? hint}) {
    return InputDecoration(
      labelText: label,
      prefixText: prefix,
      suffixText: suffix,
      hintText: hint,
      errorMaxLines: 2,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
          child: Form(
            key: _formKey,
            onChanged: () {
              if (_serverError != null) setState(() => _serverError = null);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'EDIT LISTING',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: kSheetGreenDark),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _titleCtrl,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.sentences,
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a listing title' : null,
                  decoration: _decoration('Listing title'),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _priceCtrl,
                        enabled: !_saving,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        validator: (v) {
                          final value = parseAmount(v ?? '');
                          if (value == null) return 'Enter a price';
                          if (roundedToCents(value) <= 0) return 'Price must be at least ₱0.01';
                          return null;
                        },
                        decoration: _decoration('Price per kg', prefix: '₱ '),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _stockCtrl,
                        enabled: !_saving,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        validator: (v) {
                          final value = parseAmount(v ?? '');
                          if (value == null) return 'Enter the stock';
                          if (value < 0) return 'Stock can\'t be negative';
                          return null;
                        },
                        decoration: _decoration('Available stock', suffix: 'kg'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _batchCtrl,
                  enabled: !_saving,
                  decoration: _decoration('Batch number (optional)', hint: 'e.g. BATCH-2026-04'),
                ),
                if (_serverError != null) ...[
                  const SizedBox(height: 12),
                  FormErrorBanner(_serverError!),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kSheetGreen,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _saving
                        ? const ButtonSpinner()
                        : const Text('Save changes', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
