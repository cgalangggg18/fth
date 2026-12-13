import '../utils/crop_icons.dart';
import 'buyer_marketplace_models.dart';

class FarmerListingModel {
  final String listingId;
  final String? cropId;
  final int? farmId;
  final int? cropTypeId;
  final String? calendarId;
  final String title;
  final String cropName;
  final String farmName;
  final String? batchNumber;
  final double pricePerKg;
  final double availableStockKg;
  final bool isActive;
  final String? imageUrl;
  final List<StagePhoto> stagePhotos;

  FarmerListingModel({
    required this.listingId,
    this.cropId,
    this.farmId,
    this.cropTypeId,
    this.calendarId,
    required this.title,
    required this.cropName,
    required this.farmName,
    this.batchNumber,
    required this.pricePerKg,
    required this.availableStockKg,
    required this.isActive,
    this.imageUrl,
    this.stagePhotos = const [],
  });

  bool get isSoldOut => availableStockKg <= 0;
  /// Emoji and tint for this crop, from the crop name or else the title.
  CropIconData get cropIcon => CropIcons.cropIconForAny([cropName, title]);
  String get cropEmoji => cropIcon.emoji;

  /// A copy with the given fields replaced. Pass [clearBatchNumber] or
  /// [clearImageUrl] to remove that value (a null argument means "keep the
  /// current one").
  FarmerListingModel copyWith({
    String? cropId,
    String? title,
    String? batchNumber,
    bool clearBatchNumber = false,
    double? pricePerKg,
    double? availableStockKg,
    bool? isActive,
    String? imageUrl,
    bool clearImageUrl = false,
    List<StagePhoto>? stagePhotos,
  }) {
    return FarmerListingModel(
      listingId: listingId,
      cropId: cropId ?? this.cropId,
      farmId: farmId,
      cropTypeId: cropTypeId,
      calendarId: calendarId,
      title: title ?? this.title,
      cropName: cropName,
      farmName: farmName,
      batchNumber: clearBatchNumber ? null : (batchNumber ?? this.batchNumber),
      pricePerKg: pricePerKg ?? this.pricePerKg,
      availableStockKg: availableStockKg ?? this.availableStockKg,
      isActive: isActive ?? this.isActive,
      imageUrl: clearImageUrl ? null : (imageUrl ?? this.imageUrl),
      stagePhotos: stagePhotos ?? this.stagePhotos,
    );
  }

  factory FarmerListingModel.fromJson(Map<String, dynamic> json) {
    double parseNum(dynamic value) {
      if (value == null) return 0.0;
      if (value is num) return value.toDouble();
      if (value is String) {
        return double.tryParse(value.replaceAll(RegExp(r'[^\d.]'), '')) ?? 0.0;
      }
      return 0.0;
    }

    String? text(dynamic value) {
      if (value == null || value is Map || value is List) return null;
      final s = value.toString().trim();
      return (s.isEmpty || s == 'null') ? null : s;
    }

    // An id may arrive flat ("crop_id": 16) or as a nested object
    // ("crop": {"crop_id": 16, ...}); never stringify the whole map.
    String? idFrom(dynamic value, [List<String> keys = const ['id']]) {
      if (value is Map) {
        for (final key in keys) {
          final found = text(value[key]);
          if (found != null) return found;
        }
        return null;
      }
      return text(value);
    }

    final crop = json['crop'];
    final farm = json['farm'];
    final calendar = json['calendar'];

    final cropId = idFrom(json['crop_id']) ?? idFrom(crop, const ['crop_id', 'id']);
    final farmId = idFrom(json['farm_id']) ?? idFrom(farm, const ['farm_id', 'id']);
    final cropTypeId = idFrom(json['crop_type_id']) ??
        (crop is Map ? idFrom(crop['crop_type_id'] ?? crop['crop_type'], const ['crop_type_id', 'id']) : null);
    final calendarId = idFrom(json['calendar_id']) ?? idFrom(calendar, const ['calendar_id', 'id']);

    final nestedCropName = crop is Map ? text(crop['crop_name'] ?? crop['name']) : null;
    final nestedFarmName = farm is Map ? text(farm['farm_name'] ?? farm['name']) : null;
    // A bare "farm" value is usually the farm's id, which is not a name.
    final flatFarmName = farm is String && double.tryParse(farm) == null ? text(farm) : null;

    List<StagePhoto> photos = [];
    if (json['stage_photos'] is List) {
      photos = (json['stage_photos'] as List)
          .whereType<Map>()
          .map((item) => StagePhoto.fromJson(Map<String, dynamic>.from(item)))
          .toList();
    }

    final isActiveRaw = json['is_active'];

    return FarmerListingModel(
      listingId: (json['listing_id'] ?? json['id'] ?? '').toString(),
      cropId: cropId,
      farmId: farmId == null ? null : int.tryParse(farmId),
      cropTypeId: cropTypeId == null ? null : int.tryParse(cropTypeId),
      calendarId: calendarId,
      title: text(json['title']) ?? text(json['crop_name']) ?? nestedCropName ?? 'Farm Produce Listing',
      cropName: text(json['crop_name']) ?? nestedCropName ?? text(json['title']) ?? 'Produce',
      farmName: text(json['farm_name']) ?? nestedFarmName ?? flatFarmName ?? 'My Farm',
      batchNumber: text(json['batch_number']),
      pricePerKg: parseNum(json['price_per_kg'] ?? json['price']),
      availableStockKg: parseNum(json['available_stock_kg'] ?? json['stock_quantity'] ?? json['stock']),
      isActive: isActiveRaw == true || isActiveRaw == 1 || isActiveRaw?.toString().toLowerCase() == 'true',
      imageUrl: text(json['image_url']) ?? text(json['image']),
      stagePhotos: photos,
    );
  }

  Map<String, dynamic> toJson() => {
    'listing_id': listingId,
    'crop_id': cropId,
    'farm_id': farmId,
    'crop_type_id': cropTypeId,
    'calendar_id': calendarId,
    'title': title,
    'crop_name': cropName,
    'farm_name': farmName,
    'batch_number': batchNumber,
    'price_per_kg': pricePerKg,
    'available_stock_kg': availableStockKg,
    'is_active': isActive,
    'image_url': imageUrl,
    'stage_photos': stagePhotos.map((e) => e.toJson()).toList(),
  };
}
