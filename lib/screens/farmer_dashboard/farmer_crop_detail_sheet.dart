import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;
import '../../widgets/regional_calendar_card.dart';
import '../../widgets/freshness_chip.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../utils/stable_network_image.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/farmer_listing_model.dart';
import '../../services/farmer_service.dart';
import '../../services/opex_service.dart' show OpexService;
import '../../utils/crop_icons.dart';
import '../../utils/custom_crop.dart';
import '../../utils/number_input.dart';
import 'crop_calendar_editor.dart';
import 'crop_sheet_common.dart';
import 'crop_stage_photos_section.dart';
import 'form_back_guard.dart';
import 'listing_pricing_section.dart';
import '../../services/listing_management_service.dart';
import '../../localization/app_phrases.dart';
import '../../utils/capitalize_input.dart';

/// Management sheet for one of the farmer's listings, opened from Home with
/// `showModalBottomSheet(isScrollControlled: true)`. Tabs: overview (price,
/// stock, visibility), crop calendar, pricing & expenses, growth photos.
/// The parts of the crop sheet, each a section that opens and closes.
enum CropSection { overview, calendar, pricing, photos }

class FarmerCropDetailSheet extends StatefulWidget {
  final FarmerListingModel listing;
  final VoidCallback onRefreshNeeded;

  /// The section open when the sheet opens.
  final CropSection initialSection;

  const FarmerCropDetailSheet({
    super.key,
    required this.listing,
    required this.onRefreshNeeded,
    this.initialSection = CropSection.overview,
  });

  @override
  State<FarmerCropDetailSheet> createState() => _FarmerCropDetailSheetState();
}

class _FarmerCropDetailSheetState extends State<FarmerCropDetailSheet> {
  // Snackbars go to this sheet's own messenger; the Home scaffold's would be
  // hidden behind the sheet.
  final GlobalKey<ScaffoldMessengerState> _messengerKey = GlobalKey<ScaffoldMessengerState>();

  late FarmerListingModel _listing;

  /// The open section, or null when all are closed.
  late CropSection? _open = widget.initialSection;

  /// Keeps the sections (and unsaved calendar edits) alive while the open
  /// section changes or all are closed.
  final GlobalKey _sectionsKey = GlobalKey();

  bool _refreshing = true;
  String? _refreshError;

  /// Bumped on every successful write so a refresh that started earlier
  /// can't overwrite newer values with a stale copy.
  int _writeCount = 0;

  bool _togglingActive = false;

  /// True while the crop photo is being uploaded or removed.
  bool _photoBusy = false;

  /// Bumped when the calendar is saved so the pricing tab re-reads pricing.
  int _pricingRevision = 0;

  /// The crop calendar, to tell a Preorder listing (no stock yet) from a
  /// sold-out one.
  ListingCalendar? _calendar;

  @override
  void initState() {
    super.initState();
    _listing = widget.listing;
    _refreshListing();
    // The list already carries it; ask only when it didn't.
    _calendar = widget.listing.calendar;
    if (_calendar == null) _loadCalendar();
  }

  Future<void> _loadCalendar() async {
    final r = await ListingManagementService.instance.fetchCalendar(_listing.listingId);
    if (!mounted || !r.success || r.data == null) return;
    setState(() => _calendar = r.data);
  }

  void _snack(String message, {bool error = false}) {
    final messenger = _messengerKey.currentState;
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: TrText(message),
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
          _calendar = fresh.calendar ?? _calendar;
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

  bool _removing = false;

  /// Asks to confirm, then soft-deletes the listing on the server. Only a
  /// confirmed server delete closes the sheet, so a crop is never hidden
  /// on the phone while it still exists on the server.
  Future<void> _removeListing() async {
    if (_removing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: TrText('Remove {crop}?', values: {'crop': context.cropName(_listing.title)}),
        content: const TrText(
          'This listing will be removed from your crops and from the buyer marketplace. '
          'Orders already placed are kept. This cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const TrText('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const TrText('Remove', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _removing = true);
    final result = await ListingManagementService().deleteListing(_listing.listingId);
    if (!mounted) return;
    setState(() => _removing = false);
    if (result.success) {
      widget.onRefreshNeeded();
      final messenger = ScaffoldMessenger.maybeOf(context);
      final removed = context.trf('{crop} was removed.', {'crop': context.cropName(_listing.title)});
      Navigator.of(context).pop();
      messenger?.showSnackBar(SnackBar(content: Text(removed)));
    } else {
      _snack(result.message, error: true);
    }
  }

  Future<void> _openEditForm() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      // Back or a tap outside closes it, asking first about unsaved edits.
      enableDrag: false,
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
        farmerDelivers: edits.farmerDelivers,
      );
    });
    widget.onRefreshNeeded();
    _snack('Listing updated.');
    // Show what the server actually saved (e.g. its rounding).
    _refreshListing();
  }

  // --- Crop photo ------------------------------------------------------

  /// Lets the farmer replace or remove the crop's main photo.
  Future<void> _changePhoto() async {
    if (_photoBusy) return;
    final cropId = _listing.cropId?.trim();
    if (cropId == null || cropId.isEmpty) {
      _snack('This listing is not linked to a crop record, so its photo can\'t be changed here.', error: true);
      return;
    }
    final hasPhoto = resolveMediaUrl(_listing.imageUrl) != null;
    final choice = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: kSheetGreenDark),
              title: const TrText('Take a photo'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: kSheetGreenDark),
              title: const TrText('Choose from gallery'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            if (hasPhoto)
              ListTile(
                leading: Icon(Icons.delete_outline, color: AppColors.ink(Colors.red.shade700)),
                title: TrText('Remove photo', style: TextStyle(color: AppColors.ink(Colors.red.shade700))),
                onTap: () => Navigator.pop(ctx, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;

    if (choice == 'remove') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const TrText('Remove this photo?'),
          content: const TrText('Buyers will see the crop icon instead until you add a new photo.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.ink(Colors.red.shade700)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const TrText('Remove'),
            ),
          ],
        ),
      );
      if (confirmed == true && mounted) await _savePhoto(() => sheetRemoveCropPhoto(cropId), removed: true);
      return;
    }

    final source = choice == 'camera' ? ImageSource.camera : ImageSource.gallery;
    final XFile? file;
    try {
      file = await ImagePicker().pickImage(source: source, imageQuality: 80, maxWidth: 2048, maxHeight: 2048);
    } catch (_) {
      _snack(
        source == ImageSource.camera
            ? 'Couldn\'t open the camera. Check that the app is allowed to use it.'
            : 'Couldn\'t open your photos. Check that the app is allowed to access them.',
        error: true,
      );
      return;
    }
    if (file == null || !mounted) return;
    await _savePhoto(() => sheetUploadCropPhoto(cropId, file!.path));
  }

  /// Runs a photo change with a spinner, then reloads the listing so the
  /// sheet shows the photo the server now has.
  Future<void> _savePhoto(Future<SheetOpResult> Function() save, {bool removed = false}) async {
    setState(() => _photoBusy = true);
    final result = await save();
    if (!mounted) return;
    if (result.success) {
      setState(() {
        _writeCount++;
        if (removed) _listing = _listing.copyWith(clearImageUrl: true);
      });
      widget.onRefreshNeeded();
      await _refreshListing();
      if (!mounted) return;
    }
    setState(() => _photoBusy = false);
    _snack(result.success ? result.message : 'Photo not changed. ${result.message}', error: !result.success);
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
    setState(() {
      _pricingRevision++;
      // A list requested before this save has the old dates.
      _writeCount++;
    });
    _loadCalendar();
    widget.onRefreshNeeded();
    // The Crops tab shows the stage from these dates: re-read them there too.
    OpexService.instance.retryListing(_listing.listingId);
  }

  /// The pricing tab saved an expense or the markup. Its expense edits and
  /// deletes don't go through the shared OPEX cache, so re-read this crop's
  /// expenses there too: the Crops tab and Expenses screen totals then update.
  void _onPricingChanged() {
    widget.onRefreshNeeded();
    OpexService.instance.refreshListingTotals(_listing.listingId);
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
          body: Column(
            children: [
              // Pull down here, X, Back or a tap outside closes it, asking
              // first about unsaved calendar edits.
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 8),
                decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
              ),
              _buildHeader(),
              const Divider(height: 1),
              for (final section in CropSection.values) ...[
                _sectionHeader(section),
                if (section == _open) Expanded(child: _sections()),
              ],
              // All closed: the sections stay built (hidden) so nothing typed is lost.
              if (_open == null) Offstage(child: SizedBox(height: 1, child: _sections())),
              if (_open == null) const Spacer(),
            ],
          ),
        ),
      ),
    );
  }

  /// All four sections, only the open one shown.
  Widget _sections() {
    return IndexedStack(
      key: _sectionsKey,
      index: (_open ?? CropSection.overview).index,
      children: [
        Builder(builder: _buildOverview),
        CropCalendarEditor(
          listingId: _listing.listingId,
          cropName: _listing.cropName.trim().isNotEmpty ? _listing.cropName : _listing.title,
          photoStages: {for (final p in _listing.stagePhotos) p.stage.trim().toLowerCase()},
          onSaved: _onCalendarSaved,
        ),
        ListingPricingSection(
          listingId: _listing.listingId,
          currentPricePerKg: _listing.pricePerKg,
          availableStockKg: _listing.availableStockKg,
          revision: _pricingRevision,
          onApplyPrice: _applyPrice,
          onChanged: _onPricingChanged,
        ),
        CropStagePhotosSection(
          key: ValueKey('photos-${_listing.cropId}'),
          cropId: _listing.cropId,
          initialPhotos: _listing.stagePhotos,
          onChanged: widget.onRefreshNeeded,
        ),
      ],
    );
  }

  /// A section's row: icon, name, a short summary and ▾/▴. Tap to open or close.
  Widget _sectionHeader(CropSection section) {
    final open = section == _open;
    final (IconData icon, String title, String summary) = switch (section) {
      CropSection.overview => (Icons.info_outline, 'Overview', _overviewSummary()),
      CropSection.calendar => (Icons.calendar_month_outlined, 'Calendar', _calendarSummary()),
      CropSection.pricing => (Icons.sell_outlined, 'Pricing', '${_peso.format(_listing.pricePerKg)} / kg'),
      CropSection.photos => (
          Icons.photo_library_outlined,
          'Photos',
          _listing.stagePhotos.isEmpty ? 'No growth photos yet' : '${_listing.stagePhotos.length} growth photo(s)',
        ),
    };
    return Material(
      color: open ? AppColors.pale(kSheetGreenLight) : AppColors.surface,
      child: InkWell(
        onTap: () => setState(() => _open = open ? null : section),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade200))),
          child: Row(
            children: [
              Icon(icon, color: kSheetGreenDark, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TrText(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: kSheetGreenDark)),
                    if (!open)
                      TrText(
                        summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
                      ),
                  ],
                ),
              ),
              AnimatedRotation(
                turns: open ? 0.5 : 0,
                duration: const Duration(milliseconds: 200),
                child: const Icon(Icons.expand_more, color: kSheetGreenDark),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _overviewSummary() {
    final preorder = _listing.isSoldOut && _calendar?.preorderLimitKg != null;
    if (preorder) return 'Pre-order';
    if (_listing.isSoldOut) return 'Sold out';
    return _listing.isActive ? 'On sale · ${_kgFormat.format(_listing.availableStockKg)} kg' : 'Hidden from buyers';
  }

  String _calendarSummary() {
    final c = _calendar;
    final start = c?.harvestingStart;
    if (start == null) return 'No harvest dates yet';
    final end = c?.harvestingEnd;
    return end == null || end == start
        ? 'Harvest ${formatSheetDate(start)}'
        : 'Harvest ${formatSheetDate(start)} – ${formatSheetDate(end)}';
  }

  static final NumberFormat _peso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);
  static final NumberFormat _kgFormat = NumberFormat('#,##0.##');

  Widget _buildHeader() {
    final subtitle = [
      if (_listing.cropName.trim().isNotEmpty && _listing.cropName != _listing.title) context.cropName(_listing.cropName),
      (_listing.batchNumber == null || _listing.batchNumber!.trim().isEmpty) ? context.tr('No batch number') : _listing.batchNumber!,
    ].join(' • ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
      child: Row(
        children: [
          _ListingThumbnail(
            imageUrl: _listing.imageUrl,
            crop: _listing.cropIcon,
            busy: _photoBusy,
            onTap: _changePhoto,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.cropName(_listing.title),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: AppColors.text),
                ),
                const SizedBox(height: 2),
                TrText(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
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
    // No stock but a calendar with an expected harvest: Preorders, not sold out.
    final preorderKg = listing.isSoldOut ? _calendar?.preorderLimitKg : null;
    final soldOut = listing.isSoldOut && preorderKg == null;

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
            TrText('Checking for the latest details…', style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600))),
            const SizedBox(height: 10),
          ],
          if (_refreshError != null) ...[
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
              decoration: BoxDecoration(
                color: AppColors.pale(Colors.amber.shade50),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.amber.shade200),
              ),
              child: Row(
                children: [
                  Icon(Icons.sync_problem, color: AppColors.ink(Colors.amber.shade900), size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TrText(
                      'Couldn\'t refresh this listing. $_refreshError\nShowing the details from your Home list.',
                      style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.amber.shade900)),
                    ),
                  ),
                  TextButton(onPressed: _refreshing ? null : _refreshListing, child: const TrText('Retry')),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          // Price, stock and the listing's details, with the button that
          // changes them.
          SheetCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _stat('Price per kg', formatPeso(listing.pricePerKg), kSheetGreenDark)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: preorderKg != null
                          ? _stat(
                              'Pre-order (estimated)',
                              context.trf('Up to {kg}', {'kg': formatKg(preorderKg)}),
                              const Color(0xFFE65100),
                            )
                          : _stat(
                              soldOut ? 'Sold out' : 'Available stock',
                              formatKg(listing.availableStockKg),
                              soldOut ? Colors.red.shade700 : kSheetGreenDark,
                            ),
                    ),
                  ],
                ),
                const Divider(height: 24),
                _detailRow('Listing title', context.cropName(listing.title)),
                _detailRow('Crop', context.cropName(listing.cropName)),
                // A typed crop: say why the type reads "Other".
                if (listing.isCustomCrop) _detailRow('Crop type', context.trf('{type} (crop not in the list)', {'type': context.cropName(listing.cropTypeName)})),
                _detailRow(
                  'Batch number',
                  (listing.batchNumber == null || listing.batchNumber!.trim().isEmpty) ? 'Not set' : listing.batchNumber!,
                ),
                if (listing.freshness != null) ...[
                  const SizedBox(height: 6),
                  Align(alignment: Alignment.centerLeft, child: FreshnessChip(freshness: listing.freshness)),
                ],
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: _togglingActive ? null : _openEditForm,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kSheetGreen,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.edit_outlined),
                  label: const TrText('Edit title, price & stock', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SheetCard(
            padding: EdgeInsets.zero,
            child: Material(
              color: Colors.transparent,
              child: Column(
                children: [
                  SwitchListTile(
                    activeThumbColor: kSheetGreen,
                    title: const TrText('Visible to buyers', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                    subtitle: TrText(
                      _togglingActive
                          ? 'Saving…'
                          : (listing.isActive
                              ? 'Buyers can find this listing in the marketplace.'
                              // The server can't delete a listing: hiding is how a
                              // farmer takes a crop off the market.
                              : 'Hidden from the buyer marketplace. Your sales and expenses are kept.'),
                      style: const TextStyle(fontSize: 12),
                    ),
                    secondary: _togglingActive
                        ? const ButtonSpinner(color: kSheetGreen)
                        : _tileIcon(listing.isActive ? Icons.visibility : Icons.visibility_off),
                    value: listing.isActive,
                    onChanged: _togglingActive ? null : _toggleVisibility,
                  ),
                  Divider(height: 1, color: Colors.grey.shade200),
                  ListTile(
                    leading: _tileIcon(Icons.add_a_photo_outlined),
                    title: const TrText('Crop photo', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                    subtitle: TrText(
                      _photoBusy ? 'Saving the photo…' : 'The main photo buyers see. Change or remove it.',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _photoBusy ? null : _changePhoto,
                  ),
                ],
              ),
            ),
          ),
          // The crop type's usual seasons, beside the Farmer's own calendar.
          if (listing.cropTypeId != null) RegionalCalendarCard(cropTypeId: listing.cropTypeId!),
          const SizedBox(height: 20),
          // Last, away from the everyday buttons.
          OutlinedButton.icon(
            onPressed: _removing ? null : _removeListing,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red.shade700,
              side: BorderSide(color: Colors.red.shade200),
              minimumSize: const Size(0, 46),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: _removing ? const ButtonSpinner(color: Colors.red) : const Icon(Icons.delete_outline),
            label: const TrText('Remove listing', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  /// A small grey label over a big figure.
  Widget _stat(String label, String value, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TrText(label, style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.grey.shade700))),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: color)),
          ),
        ],
      );

  /// The round icon at the start of a row.
  Widget _tileIcon(IconData icon) => CircleAvatar(
        backgroundColor: AppColors.pale(kSheetGreenLight),
        child: Icon(icon, color: kSheetGreenDark, size: 20),
      );

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: TrText(label, style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.grey.shade600))),
          ),
          Expanded(
            child: TrText(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: value == 'Not set' ? Colors.grey.shade500 : AppColors.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The crop photo in the sheet header. Tapping it changes the photo; a
/// spinner covers it while a change is being saved.
class _ListingThumbnail extends StatelessWidget {
  final String? imageUrl;
  final CropIconData crop;
  final bool busy;
  final VoidCallback onTap;

  const _ListingThumbnail({required this.imageUrl, required this.crop, required this.busy, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final url = resolveMediaUrl(imageUrl);
    // No photo: the crop's emoji on its own tint (same as the other screens).
    final fallback = Container(
      color: crop.color.withValues(alpha: 0.12),
      alignment: Alignment.center,
      child: TrText(crop.emoji, style: const TextStyle(fontSize: 30)),
    );
    return Tooltip(
      message: 'Change photo',
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: busy ? null : onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: 58,
                height: 58,
                child: url == null
                    ? fallback
                    : Image(image: StableNetworkImage(url), fit: BoxFit.cover, errorBuilder: (context, error, stack) => fallback),
              ),
            ),
            if (busy)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Center(child: ButtonSpinner()),
                ),
              )
            else
              Positioned(
                right: -4,
                bottom: -4,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: kSheetGreen,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: const Icon(Icons.photo_camera, size: 12, color: Colors.white),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Price and stock are saved with 2 decimals in a 12-digit field on the
/// server, so allow at most 10 digits before the dot and 2 after it.
final TextInputFormatter _amountFormatter = DecimalInput.formatter(decimals: 2, maxIntegerDigits: 10);

/// Title and batch number are at most 255 characters on the server.
final TextInputFormatter _textLimit = LengthLimitingTextInputFormatter(255);

/// Fields a successful edit PATCH sent. Null means "not changed"; an empty
/// [batchNumber] means the batch number was cleared.
typedef _ListingEdits = ({String? title, double? pricePerKg, double? availableStockKg, String? batchNumber, bool? farmerDelivers});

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

  late bool _farmerDelivers = widget.listing.farmerDelivers;
  bool _saving = false;
  String? _serverError;

  static String _plainNumber(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  /// Any field differs from the listing as it was opened.
  bool get _hasChanges {
    final l = widget.listing;
    return _titleCtrl.text != l.title ||
        _priceCtrl.text != l.pricePerKg.toStringAsFixed(2) ||
        _stockCtrl.text != _plainNumber(l.availableStockKg) ||
        _batchCtrl.text != (l.batchNumber ?? '') ||
        _farmerDelivers != l.farmerDelivers;
  }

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
    final title = CustomCrop.clean(_titleCtrl.text);
    final price = double.parse(DecimalInput.parse(_priceCtrl.text)!.toStringAsFixed(2));
    final stock = double.parse(DecimalInput.parse(_stockCtrl.text)!.toStringAsFixed(2));
    final batch = _batchCtrl.text.trim();

    final titleChanged = title != before.title;
    final priceChanged = price.toStringAsFixed(2) != before.pricePerKg.toStringAsFixed(2);
    final stockChanged = stock.toStringAsFixed(2) != before.availableStockKg.toStringAsFixed(2);
    final batchChanged = batch != (before.batchNumber ?? '').trim();

    final deliversChanged = _farmerDelivers != before.farmerDelivers;

    if (!titleChanged && !priceChanged && !stockChanged && !batchChanged && !deliversChanged) {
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
      farmerDelivers: deliversChanged ? _farmerDelivers : null,
    );

    if (result.success) {
      // Report the save even if this sheet was swiped away meanwhile.
      widget.onSaved((
        title: titleChanged ? title : null,
        pricePerKg: priceChanged ? price : null,
        availableStockKg: stockChanged ? stock : null,
        batchNumber: batchChanged ? batch : null,
        farmerDelivers: deliversChanged ? _farmerDelivers : null,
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
      labelText: context.tr(label),
      prefixText: prefix,
      suffixText: suffix,
      hintText: hint == null ? null : context.tr(hint),
      errorMaxLines: 2,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    );
  }

  /// The crop type is fixed once a listing is published, so it is shown
  /// read-only above the other fields.
  Widget _cropTypeNote(String cropType, {required bool custom}) {
    final text = custom
        ? 'Crop type: {type} (your crop isn\'t in the crop list, so buyers see the name in the title). '
            'The crop type can\'t be changed after publishing.'
        : 'Crop type: {type}. It can\'t be changed after publishing.';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.lock_outline, size: 16, color: AppColors.ink(Colors.grey.shade600)),
        const SizedBox(width: 6),
        Expanded(child: TrText(text, values: {'type': context.cropName(cropType)}, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700)))),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final custom = widget.listing.isCustomCrop;
    final cropType = CustomCrop.clean(widget.listing.cropTypeName);
    return FormBackGuard(
      isSheet: true,
      saving: _saving,
      hasChanges: () => _hasChanges,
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
                const TrText(
                  'EDIT LISTING',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: kSheetGreenDark),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _titleCtrl,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.sentences,
                  inputFormatters: [CapitalizeInput.words, _textLimit],
                  // An "Other" crop is named by its title, so its name must be valid too.
                  validator: (v) => CustomCrop.validateTitle(v, customCrop: custom),
                  decoration: _decoration(custom ? 'Crop name & listing title' : 'Listing title').copyWith(
                    helperText: custom ? context.tr('Start with your crop\'s name, e.g. "Dragon fruit – Red".') : null,
                    helperMaxLines: 3,
                  ),
                ),
                if (cropType.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _cropTypeNote(cropType, custom: custom),
                ],
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _priceCtrl,
                        enabled: !_saving,
                        keyboardType: DecimalInput.keyboard,
                        inputFormatters: [_amountFormatter],
                        // Required, more than 0, at most 2 decimals.
                        validator: DecimalInput.validator(fieldName: 'Price per kg'),
                        decoration: _decoration('Price per kg', prefix: '₱ '),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _stockCtrl,
                        enabled: !_saving,
                        keyboardType: DecimalInput.keyboard,
                        inputFormatters: [_amountFormatter],
                        // Required, 0 or more (0 = sold out).
                        validator: DecimalInput.validator(fieldName: 'Available stock', allowZero: true),
                        decoration: _decoration('Available stock', suffix: 'kg'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  textCapitalization: TextCapitalization.characters,
                  controller: _batchCtrl,
                  enabled: !_saving,
                  inputFormatters: [CapitalizeInput.capitals, _textLimit],
                  decoration: _decoration('Batch number (optional)', hint: 'e.g. BATCH-2026-04'),
                ),
                const SizedBox(height: 4),
                FarmerDeliversSwitch(
                  value: _farmerDelivers,
                  onChanged: _saving ? null : (v) => setState(() => _farmerDelivers = v),
                ),
                if (_farmerDelivers != widget.listing.farmerDelivers)
                  TrText(
                    'Orders already sent to you keep who delivers them.',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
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
                        : const TrText('Save changes', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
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
