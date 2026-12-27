import 'dart:io';
import 'package:farmm/theme/app_theme.dart';

import 'package:flutter/material.dart';
import '../../utils/stable_network_image.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/buyer_marketplace_models.dart';
import '../../services/listing_management_service.dart' show apiDate;
import '../../utils/crop_growth.dart' show clampDay, dayOf, serverToday;
import 'crop_sheet_common.dart';
import 'form_back_guard.dart';
import '../../localization/app_phrases.dart';
import '../../widgets/more_info.dart';
import '../../utils/capitalize_input.dart';

/// "Photos" tab of the crop detail sheet: growth-stage photos of the crop
/// behind this listing. Photos belong to the crop record, not the listing.
class CropStagePhotosSection extends StatefulWidget {
  /// The real crop id from the listing. Null when the listing has no crop
  /// record, in which case photos can't be shown or added.
  final String? cropId;

  /// Photos the listing JSON already carried, shown until the list loads.
  final List<StagePhoto> initialPhotos;

  /// Called after a photo was uploaded or deleted.
  final VoidCallback onChanged;

  const CropStagePhotosSection({
    super.key,
    required this.cropId,
    this.initialPhotos = const [],
    required this.onChanged,
  });

  @override
  State<CropStagePhotosSection> createState() => _CropStagePhotosSectionState();
}

int _stageOrder(String stage) {
  final index = StagePhoto.stageLabels.keys.toList().indexOf(stage.toLowerCase());
  return index < 0 ? StagePhoto.stageLabels.length : index;
}

class _CropStagePhotosSectionState extends State<CropStagePhotosSection> {
  List<StagePhoto>? _photos;
  bool _loading = false;
  String? _error;
  String? _deletingId;

  String? get _cropId {
    final id = widget.cropId?.trim();
    return (id == null || id.isEmpty) ? null : id;
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialPhotos.isNotEmpty) _photos = _sorted(widget.initialPhotos);
    if (_cropId != null) {
      _loading = true;
      _load();
    }
  }

  List<StagePhoto> _sorted(List<StagePhoto> photos) {
    final list = List<StagePhoto>.from(photos);
    list.sort((a, b) {
      final byStage = _stageOrder(a.stage).compareTo(_stageOrder(b.stage));
      if (byStage != 0) return byStage;
      return (a.takenOn ?? '').compareTo(b.takenOn ?? '');
    });
    return list;
  }

  Future<void> _load() async {
    final cropId = _cropId;
    if (cropId == null) return;
    if (!_loading) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final result = await fetchStagePhotos(cropId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result.success && result.data != null) {
        _photos = _sorted(result.data!);
        _error = null;
      } else {
        _error = result.message;
      }
    });
  }

  Future<void> _openUploadForm() async {
    final cropId = _cropId;
    if (cropId == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      // Back or a tap outside closes it, asking first if a photo was picked.
      enableDrag: false,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _StagePhotoUploadSheet(cropId: cropId, onUploaded: _onUploaded),
    );
  }

  /// Runs even if the upload sheet was swiped away while uploading.
  Future<void> _onUploaded(String message) async {
    if (!mounted) return;
    showSheetSnack(context, message);
    widget.onChanged();
    await _load();
  }

  Future<void> _openViewer(StagePhoto photo) async {
    final wantsDelete = await showDialog<bool>(
      context: context,
      builder: (_) => _PhotoViewerDialog(photo: photo),
    );
    if (wantsDelete == true && mounted) await _delete(photo);
  }

  Future<void> _delete(StagePhoto photo) async {
    final cropId = _cropId;
    final photoId = photo.id;
    if (cropId == null || photoId == null || _deletingId != null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const TrText('Delete this photo?'),
        content: Text(
          '${photo.stageLabel}${photo.takenOn == null ? '' : ' · ${formatServerDate(photo.takenOn)}'}\n\n'
          '${context.tr('Buyers will no longer see it. This can\'t be undone.')}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.ink(Colors.red.shade700)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const TrText('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deletingId = photoId);
    final result = await sheetDeleteStagePhoto(cropId, photoId);
    if (!mounted) return;
    setState(() {
      _deletingId = null;
      if (result.success) {
        _photos = (_photos ?? const <StagePhoto>[]).where((p) => p.id != photoId).toList();
      }
    });
    if (result.success) {
      showSheetSnack(context, 'Photo deleted.');
      widget.onChanged();
    } else {
      showSheetSnack(context, result.message, error: true);
    }
  }

  // --- UI --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final cropId = _cropId;
    return RefreshIndicator(
      color: kSheetGreen,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          const MoreInfo(
            summary: 'Why add growth photos?',
            details: ['Show buyers how this crop is doing: land preparation, planting, growing, harvest and packing.'],
          ),
          const SizedBox(height: 12),
          ..._buildBody(cropId),
        ],
      ),
    );
  }

  List<Widget> _buildBody(String? cropId) {
    if (cropId == null) {
      return const [
        SheetEmptyState(
          icon: Icons.no_photography_outlined,
          title: 'Photos need a crop record',
          message: 'Growth photos are saved on the crop this listing was made from, but this listing is not '
              'linked to a crop record, so photos can\'t be added here.',
        ),
      ];
    }

    final photos = _photos;
    if (photos == null) {
      if (_loading) {
        return const [
          SizedBox(height: 40),
          Center(child: CircularProgressIndicator(color: kSheetGreen)),
        ];
      }
      return [SheetErrorState(message: _error ?? 'Couldn\'t load growth photos.', onRetry: _load)];
    }

    return [
      if (_loading) ...[
        const LinearProgressIndicator(color: kSheetGreen, minHeight: 2),
        const SizedBox(height: 10),
      ],
      if (_error != null) ...[
        Row(
          children: [
            Expanded(
              child: TrText(
                'Showing the last loaded photos. {error}',
                values: {'error': _error},
                style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.red.shade700)),
              ),
            ),
            TextButton(onPressed: _loading ? null : _load, child: const TrText('Retry')),
          ],
        ),
        const SizedBox(height: 8),
      ],
      if (photos.isEmpty)
        SheetEmptyState(
          icon: Icons.photo_library_outlined,
          title: 'No growth photos yet',
          message: 'Photos help buyers trust a pre-order. Add one for each stage as the crop grows.',
          action: OutlinedButton.icon(
            onPressed: _openUploadForm,
            icon: const Icon(Icons.add_a_photo_outlined),
            label: const TrText('Add first photo'),
            style: OutlinedButton.styleFrom(foregroundColor: kSheetGreenDark),
          ),
        )
      else ...[
        // Same as the expenses in Pricing: the list in a card, then "Add".
        SheetCard(
          padding: const EdgeInsets.all(12),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: photos.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 12,
              crossAxisSpacing: 10,
              childAspectRatio: 0.72,
            ),
            itemBuilder: (context, index) => _photoTile(photos[index]),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _openUploadForm,
          icon: const Icon(Icons.add_a_photo_outlined, size: 18),
          label: const TrText('Add photo', style: TextStyle(fontWeight: FontWeight.bold)),
          style: OutlinedButton.styleFrom(
            foregroundColor: kSheetGreenDark,
            side: const BorderSide(color: kSheetGreen),
            minimumSize: const Size(0, 44),
          ),
        ),
      ],
    ];
  }

  Widget _photoTile(StagePhoto photo) {
    final deleting = photo.id != null && photo.id == _deletingId;
    final date = formatServerDate(photo.takenOn);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: deleting ? null : () => _openViewer(photo),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The image takes whatever the two text lines leave, so large
          // system font sizes shrink the thumbnail instead of overflowing.
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: _StagePhotoImage(url: resolveMediaUrl(photo.photoUrl), fit: BoxFit.cover),
                ),
                if (deleting)
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Center(child: ButtonSpinner()),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          TrText(
            photo.stageLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: kSheetGreenDark),
          ),
          TrText(
            date ?? 'No date',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
          ),
        ],
      ),
    );
  }
}

/// Network image with loading and broken-image placeholders.
class _StagePhotoImage extends StatelessWidget {
  final String? url;
  final BoxFit fit;

  const _StagePhotoImage({required this.url, required this.fit});

  Widget _placeholder(IconData icon, String text) {
    return Container(
      color: AppColors.pale(kSheetGreenLight),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(8),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: kSheetGreen),
            const SizedBox(height: 4),
            TrText(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: kSheetGreenDark)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    if (url == null) return _placeholder(Icons.image_not_supported_outlined, 'No image');
    return Image(
      image: StableNetworkImage(url),
      fit: fit,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return Container(
          color: AppColors.pale(kSheetGreenLight),
          alignment: Alignment.center,
          child: const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2, color: kSheetGreen),
          ),
        );
      },
      errorBuilder: (context, error, stack) => _placeholder(Icons.broken_image_outlined, 'Couldn\'t load'),
    );
  }
}

/// Larger view of one photo. Pops `true` when the farmer asks to delete it.
class _PhotoViewerDialog extends StatelessWidget {
  final StagePhoto photo;

  const _PhotoViewerDialog({required this.photo});

  @override
  Widget build(BuildContext context) {
    final date = formatServerDate(photo.takenOn);
    final maxImageHeight = MediaQuery.sizeOf(context).height * 0.55;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: Colors.black,
            // In landscape 55% of the height can be under 200; min must not exceed max.
            constraints: BoxConstraints(
              maxHeight: maxImageHeight,
              minHeight: maxImageHeight < 200 ? maxImageHeight : 200,
            ),
            child: InteractiveViewer(
              maxScale: 4,
              child: _StagePhotoImage(url: resolveMediaUrl(photo.photoUrl), fit: BoxFit.contain),
            ),
          ),
          // Scrolls when a long caption at a large text size would not fit
          // under the image on a small phone.
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TrText(
                    photo.stageLabel,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: kSheetGreenDark),
                  ),
                  const SizedBox(height: 2),
                  TrText(date == null ? 'Date not recorded' : 'Taken {date}', values: {'date': date},
                      style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600))),
                  if (photo.caption != null) ...[
                    const SizedBox(height: 8),
                    TrText(photo.caption!, style: const TextStyle(fontSize: 13)),
                  ],
                  if (!photo.canDelete) ...[
                    const SizedBox(height: 8),
                    TrText(
                      'This photo can\'t be deleted from the app because the server did not send its id.',
                      style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Row(
              children: [
                if (photo.canDelete)
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: AppColors.ink(Colors.red.shade700)),
                    onPressed: () => Navigator.pop(context, true),
                    icon: const Icon(Icons.delete_outline),
                    label: const TrText('Delete'),
                  ),
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(context, false), child: const TrText('Close')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Picks a photo (camera or gallery) and uploads it for one growth stage.
/// Stays open with the farmer's input until the upload succeeds.
class _StagePhotoUploadSheet extends StatefulWidget {
  final String cropId;
  final Future<void> Function(String message) onUploaded;

  const _StagePhotoUploadSheet({required this.cropId, required this.onUploaded});

  @override
  State<_StagePhotoUploadSheet> createState() => _StagePhotoUploadSheetState();
}

class _StagePhotoUploadSheetState extends State<_StagePhotoUploadSheet> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _captionCtrl = TextEditingController();

  String _stage = 'growing';
  late DateTime _takenOn = _latestTakenOn;
  String? _localPath;
  bool _picking = false;
  bool _uploading = false;
  String? _error;

  @override
  void dispose() {
    _captionCtrl.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    if (_picking || _uploading) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final file = await _picker.pickImage(source: source, imageQuality: 80, maxWidth: 2048, maxHeight: 2048);
      if (!mounted) return;
      setState(() {
        _picking = false;
        if (file != null) _localPath = file.path;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _error = source == ImageSource.camera
            ? 'Couldn\'t open the camera. Check that the app is allowed to use it.'
            : 'Couldn\'t open your photos. Check that the app is allowed to access them.';
      });
    }
  }

  /// Latest date a photo may have been taken: today, or the server's today
  /// if that is earlier. The server runs on UTC and refuses future dates, and
  /// before 8 AM in the Philippines its date is still yesterday.
  DateTime get _latestTakenOn {
    final local = dayOf(DateTime.now());
    final server = serverToday();
    return server.isBefore(local) ? server : local;
  }

  Future<void> _pickDate() async {
    if (_uploading) return;
    // A photo records something that already happened: past dates are fine,
    // only future dates are blocked.
    final last = _latestTakenOn;
    final first = DateTime(last.year - 10);
    final picked = await showDatePicker(
      context: context,
      initialDate: clampDay(_takenOn, first, last),
      firstDate: first,
      lastDate: last,
      helpText: context.tr('DATE TAKEN'),
    );
    if (picked != null && mounted) setState(() => _takenOn = dayOf(picked));
  }

  Future<void> _upload() async {
    if (_uploading) return;
    final path = _localPath;
    if (path == null) {
      setState(() => _error = 'Take or choose a photo first.');
      return;
    }
    // Check again on upload, not only in the picker.
    if (dayOf(_takenOn).isAfter(_latestTakenOn)) {
      setState(() => _error = 'The date taken can\'t be in the future. Pick the date again.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _uploading = true;
      _error = null;
    });

    final result = await sheetUploadStagePhoto(
      cropId: widget.cropId,
      localPath: path,
      stage: _stage,
      takenOn: apiDate(_takenOn),
      caption: _captionCtrl.text.trim(),
    );

    // Tell the photo tab even if this sheet was swiped away meanwhile.
    if (result.success) widget.onUploaded(result.message);
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _uploading = false;
      _error = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final busy = _uploading || _picking;
    return FormBackGuard(
      isSheet: true,
      saving: _uploading,
      // A picked photo or a typed caption would be lost.
      hasChanges: () => _localPath != null || _captionCtrl.text.trim().isNotEmpty,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const TrText(
                'ADD GROWTH PHOTO',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: kSheetGreenDark),
              ),
              const SizedBox(height: 14),
              if (_localPath != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: AspectRatio(
                    aspectRatio: 16 / 10,
                    child: Image.file(
                      File(_localPath!),
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stack) => Container(
                        color: AppColors.pale(kSheetGreenLight),
                        alignment: Alignment.center,
                        child: const TrText('Preview not available', style: TextStyle(color: kSheetGreenDark)),
                      ),
                    ),
                  ),
                )
              else
                Container(
                  height: 110,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: AppColors.pale(kSheetGreenLight),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kSheetGreen.withValues(alpha: 0.5)),
                  ),
                  alignment: Alignment.center,
                  child: _picking
                      ? const CircularProgressIndicator(color: kSheetGreen)
                      : const TrText(
                          'No photo chosen yet (max 5 MB)',
                          style: TextStyle(color: kSheetGreenDark, fontWeight: FontWeight.w600),
                        ),
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : () => _pick(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const TrText('Camera'),
                      style: OutlinedButton.styleFrom(foregroundColor: kSheetGreenDark),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : () => _pick(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const TrText('Gallery'),
                      style: OutlinedButton.styleFrom(foregroundColor: kSheetGreenDark),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _stage,
                decoration: InputDecoration(
                  labelText: context.tr('Growth stage'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                items: [
                  for (final entry in StagePhoto.stageLabels.entries)
                    DropdownMenuItem(value: entry.key, child: TrText(entry.value)),
                ],
                onChanged: _uploading
                    ? null
                    : (value) {
                        if (value != null) setState(() => _stage = value);
                      },
              ),
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _uploading ? null : _pickDate,
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: context.tr('Date taken'),
                    suffixIcon: const Icon(Icons.calendar_month, color: kSheetGreen),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: TrText(formatSheetDate(_takenOn)),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                inputFormatters: [CapitalizeInput.sentences],
                controller: _captionCtrl,
                enabled: !_uploading,
                maxLength: 255,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: context.tr('Caption (optional)'),
                  hintText: context.tr('e.g. First fertilizer application'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 4),
                FormErrorBanner(_error!),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: busy ? null : _upload,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kSheetGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _uploading
                      ? const ButtonSpinner()
                      : const TrText('Upload photo', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
