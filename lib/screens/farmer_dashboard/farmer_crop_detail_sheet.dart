import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../models/buyer_marketplace_models.dart';
import '../../models/farmer_listing_model.dart';
import '../../services/farmer_service.dart';
import '../../utils/crop_icons.dart';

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
  static const Color primaryGreen = Color(0xFF4CAF50);
  static const Color lightGreenBg = Color(0xFFE8F5E9);

  late bool _isActive;
  late double _currentStock;
  late double _currentPrice;
  late String _currentTitle;
  late String? _currentBatch;

  bool _isTogglingActive = false;
  List<StagePhoto> _stagePhotos = [];
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _isActive = widget.listing.isActive;
    _currentStock = widget.listing.availableStockKg;
    _currentPrice = widget.listing.pricePerKg;
    _currentTitle = widget.listing.title;
    _currentBatch = widget.listing.batchNumber;
    _stagePhotos = List.from(widget.listing.stagePhotos);
  }

  Future<void> _toggleVisibility(bool value) async {
    setState(() {
      _isTogglingActive = true;
    });

    final success = await FarmerService().updateListing(
      widget.listing.listingId,
      isActive: value,
    );

    if (mounted) {
      setState(() {
        _isTogglingActive = false;
        if (success) _isActive = value;
      });
      widget.onRefreshNeeded();
    }
  }

  void _showEditListingModal() {
    final titleCtrl = TextEditingController(text: _currentTitle);
    final priceCtrl = TextEditingController(text: _currentPrice.toStringAsFixed(2));
    final stockCtrl = TextEditingController(text: _currentStock.toStringAsFixed(2));
    final batchCtrl = TextEditingController(text: _currentBatch ?? '');

    String? qtyError;
    String? priceError;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 24,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('EDIT CROP LISTING', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: primaryGreen)),
                  const SizedBox(height: 16),

                  TextField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: 'Listing Title',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),

                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: priceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: 'Price / kg (₱)',
                            prefixText: '₱ ',
                            errorText: priceError,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: stockCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: 'Available Stock (kg)',
                            suffixText: 'kg',
                            errorText: qtyError,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  TextField(
                    controller: batchCtrl,
                    decoration: InputDecoration(
                      labelText: 'Batch Number (Optional)',
                      hintText: 'e.g. BATCH-2026-04',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 20),

                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryGreen,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () async {
                        final parsedPrice = double.tryParse(priceCtrl.text.trim());
                        final parsedStock = double.tryParse(stockCtrl.text.trim());

                        if (parsedPrice == null || parsedPrice < 0) {
                          setModalState(() => priceError = 'Price must be >= 0');
                          return;
                        }
                        if (parsedStock == null || parsedStock < 0) {
                          setModalState(() => qtyError = 'Stock must be >= 0');
                          return;
                        }

                        Navigator.pop(ctx);
                        final ok = await FarmerService().updateListing(
                          widget.listing.listingId,
                          title: titleCtrl.text.trim(),
                          pricePerKg: parsedPrice,
                          availableStockKg: parsedStock,
                          batchNumber: batchCtrl.text.trim(),
                        );

                        if (mounted && ok) {
                          setState(() {
                            _currentTitle = titleCtrl.text.trim();
                            _currentPrice = parsedPrice;
                            _currentStock = parsedStock;
                          });
                          widget.onRefreshNeeded();
                        }
                      },
                      child: const Text('Save Listing Changes', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showAddStagePhotoModal() {
    String selectedStage = 'growing';
    final dateCtrl = TextEditingController(text: DateTime.now().toIso8601String().split('T').first);
    final captionCtrl = TextEditingController();
    String? localFilePath;
    String? errorText;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 24,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('UPLOAD CROP GROWTH STAGE PHOTO', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: primaryGreen)),
                  const SizedBox(height: 12),

                  DropdownButtonFormField<String>(
                    value: selectedStage,
                    decoration: InputDecoration(
                      labelText: 'Select Growth Stage',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'land_preparation', child: Text('1. Land Preparation')),
                      DropdownMenuItem(value: 'planting', child: Text('2. Planting')),
                      DropdownMenuItem(value: 'growing', child: Text('3. Growing / Flowering')),
                      DropdownMenuItem(value: 'harvesting', child: Text('4. Harvesting')),
                      DropdownMenuItem(value: 'packing', child: Text('5. Packing & Grading')),
                    ],
                    onChanged: (val) {
                      if (val != null) setModalState(() => selectedStage = val);
                    },
                  ),
                  const SizedBox(height: 12),

                  TextFormField(
                    controller: dateCtrl,
                    readOnly: true,
                    onTap: () async {
                      final now = DateTime.now();
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: now,
                        firstDate: DateTime(2020, 1, 1),
                        lastDate: now,
                      );
                      if (picked != null) {
                        setModalState(() {
                          dateCtrl.text = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                        });
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'Date Taken (YYYY-MM-DD)',
                      suffixIcon: const Icon(Icons.calendar_month, color: primaryGreen),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),

                  TextField(
                    controller: captionCtrl,
                    maxLength: 255,
                    decoration: InputDecoration(
                      labelText: 'Caption / Stage Notes',
                      hintText: 'e.g. First fertilizer application applied.',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),

                  GestureDetector(
                    onTap: () async {
                      final XFile? photo = await _picker.pickImage(source: ImageSource.camera, imageQuality: 80);
                      if (photo != null) {
                        setModalState(() => localFilePath = photo.path);
                      }
                    },
                    child: Container(
                      height: 80,
                      decoration: BoxDecoration(
                        color: lightGreenBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: primaryGreen),
                      ),
                      child: Center(
                        child: localFilePath != null
                            ? Text('Photo Captured: ${localFilePath!.split('/').last}', style: const TextStyle(fontWeight: FontWeight.bold, color: primaryGreen))
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: const [
                                  Icon(Icons.camera_alt, color: primaryGreen),
                                  SizedBox(width: 8),
                                  Text('Tap to Capture Photo (Max 5 MB)', style: TextStyle(fontWeight: FontWeight.bold, color: primaryGreen)),
                                ],
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (errorText != null) ...[
                    Text(errorText!, style: const TextStyle(fontSize: 12, color: Colors.red, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                  ],

                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryGreen,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () async {
                        if (localFilePath == null) {
                          setModalState(() => errorText = 'Please capture a photo first.');
                          return;
                        }

                        Navigator.pop(ctx);
                        final result = await FarmerService().uploadStagePhoto(
                          cropId: widget.listing.cropId ?? widget.listing.listingId,
                          localPath: localFilePath!,
                          stage: selectedStage,
                          takenOn: dateCtrl.text,
                          caption: captionCtrl.text,
                        );

                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(result.message),
                              backgroundColor: result.success ? primaryGreen : Colors.red,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                          if (result.success) widget.onRefreshNeeded();
                        }
                      },
                      child: const Text('Upload & Save Stage Photo', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isSoldOut = _currentStock <= 0;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(CropIcons.cropEmojiFor(_currentTitle), style: const TextStyle(fontSize: 36)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_currentTitle, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black87)),
                    Text(widget.listing.farmName, style: const TextStyle(fontSize: 13, color: Colors.grey)),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.edit, color: primaryGreen),
                onPressed: _showEditListingModal,
              ),
            ],
          ),
          const Divider(height: 24),

          // STOCK & SOLD OUT BADGE
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('AVAILABLE STOCK', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.grey)),
                  Text('${_currentStock.toStringAsFixed(2)} kg', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.black87)),
                ],
              ),
              if (isSoldOut)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.red.shade100,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.red.shade400),
                  ),
                  child: const Text('Sold out', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Colors.red)),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: lightGreenBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text('₱${_currentPrice.toStringAsFixed(2)} / kg', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: primaryGreen)),
                ),
            ],
          ),
          const SizedBox(height: 16),

          // VISIBLE TO BUYERS SWITCH
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFFAFAFA),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: SwitchListTile(
              activeColor: primaryGreen,
              title: const Text('Visible to buyers', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
              subtitle: Text(_isActive ? 'Marketplace listing is active & visible.' : 'Listing is hidden from buyer marketplace.', style: const TextStyle(fontSize: 11)),
              value: _isActive,
              onChanged: _isTogglingActive ? null : (val) => _toggleVisibility(val),
            ),
          ),
          const SizedBox(height: 20),

          // GROWTH STAGE PHOTOS SECTION
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('CROP GROWTH PHOTOS', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: primaryGreen, letterSpacing: 0.8)),
              TextButton.icon(
                onPressed: _showAddStagePhotoModal,
                icon: const Icon(Icons.add_a_photo_outlined, size: 16, color: primaryGreen),
                label: const Text('ADD PHOTO', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: primaryGreen)),
              ),
            ],
          ),
          const SizedBox(height: 8),

          if (_stagePhotos.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              width: double.infinity,
              decoration: BoxDecoration(color: const Color(0xFFFAFAFA), borderRadius: BorderRadius.circular(12)),
              child: const Text('No growth stage photos added yet.\nUpload photos for Land Prep, Planting, Growing, Harvest, or Packing.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.grey)),
            )
          else
            SizedBox(
              height: 110,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _stagePhotos.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, idx) {
                  final p = _stagePhotos[idx];
                  return Container(
                    width: 130,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: lightGreenBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: primaryGreen.withValues(alpha: 0.4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(p.stageLabel, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: primaryGreen)),
                        Text(p.takenOn ?? 'Recorded', style: const TextStyle(fontSize: 10, color: Colors.black54)),
                        Text(p.caption ?? '', style: const TextStyle(fontSize: 9, color: Colors.grey), maxLines: 2, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
