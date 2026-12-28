import '../services/listing_management_service.dart' show ListingCalendar;
import '../utils/crop_icons.dart';
import '../utils/custom_crop.dart';
import 'buyer_marketplace_models.dart';
import 'freshness.dart';

class FarmerListingModel {
  final String listingId;
  final String? cropId;
  final int? farmId;
  final int? cropTypeId;
  final String? calendarId;
  final String title;

  /// The crop to show: the crop type ("Onion"), or the farmer's own crop
  /// name from the title when the type is a catch-all like "Other".
  final String cropName;

  /// The crop type exactly as the server sent it ("Onion", "Other").
  final String? cropTypeName;
  final String farmName;
  final String? batchNumber;
  final double pricePerKg;
  final double availableStockKg;
  final bool isActive;
  final String? imageUrl;
  final List<StagePhoto> stagePhotos;

  /// The current harvest's Freshness (an estimate, not proof of quality).
  final Freshness? freshness;

  /// Who carries delivered Orders: true when the Farmer does.
  final bool farmerDelivers;

  /// The crop calendar, sent with the farmer's listing list; null when the
  /// answer had none (then `listings/{id}/calendar/` has it).
  final ListingCalendar? calendar;

  FarmerListingModel({
    required this.listingId,
    this.cropId,
    this.farmId,
    this.cropTypeId,
    this.calendarId,
    required this.title,
    required this.cropName,
    this.cropTypeName,
    required this.farmName,
    this.batchNumber,
    required this.pricePerKg,
    required this.availableStockKg,
    required this.isActive,
    this.imageUrl,
    this.stagePhotos = const [],
    this.freshness,
    this.farmerDelivers = false,
    this.calendar,
  });

  bool get isSoldOut => availableStockKg <= 0;

  /// True when the farmer typed the crop name ("Other" crop type): the name
  /// lives in [title], and the crop type can't be changed on the server.
  bool get isCustomCrop => CustomCrop.isGenericType(cropTypeName);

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
    bool? farmerDelivers,
  }) {
    final newTitle = title ?? this.title;
    return FarmerListingModel(
      listingId: listingId,
      cropId: cropId ?? this.cropId,
      farmId: farmId,
      cropTypeId: cropTypeId,
      calendarId: calendarId,
      title: newTitle,
      // An "Other" crop is named by its title, so a new title renames it.
      cropName: isCustomCrop ? (CustomCrop.displayName(cropTypeName, newTitle) ?? cropName) : cropName,
      cropTypeName: cropTypeName,
      farmName: farmName,
      batchNumber: clearBatchNumber ? null : (batchNumber ?? this.batchNumber),
      pricePerKg: pricePerKg ?? this.pricePerKg,
      availableStockKg: availableStockKg ?? this.availableStockKg,
      isActive: isActive ?? this.isActive,
      imageUrl: clearImageUrl ? null : (imageUrl ?? this.imageUrl),
      stagePhotos: stagePhotos ?? this.stagePhotos,
      freshness: freshness,
      farmerDelivers: farmerDelivers ?? this.farmerDelivers,
      calendar: calendar,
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
    final typeName = text(json['crop_name']) ?? nestedCropName;
    final title = text(json['title']);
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
      title: title ?? typeName ?? 'Farm Produce Listing',
      cropName: CustomCrop.displayName(typeName, title) ?? 'Produce',
      cropTypeName: typeName,
      farmName: text(json['farm_name']) ?? nestedFarmName ?? flatFarmName ?? 'My Farm',
      batchNumber: text(json['batch_number']),
      pricePerKg: parseNum(json['price_per_kg'] ?? json['price']),
      availableStockKg: parseNum(json['available_stock_kg'] ?? json['stock_quantity'] ?? json['stock']),
      isActive: isActiveRaw == true || isActiveRaw == 1 || isActiveRaw?.toString().toLowerCase() == 'true',
      imageUrl: text(json['image_url']) ?? text(json['image']),
      stagePhotos: photos,
      freshness: Freshness.tryParse(json['freshness']),
      farmerDelivers: json['farmer_delivers'] == true,
      calendar: calendar is Map && calendar.containsKey('harvesting_start')
          ? ListingCalendar.fromJson(Map<String, dynamic>.from(calendar))
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'listing_id': listingId,
    'crop_id': cropId,
    'farm_id': farmId,
    'crop_type_id': cropTypeId,
    'calendar_id': calendarId,
    'title': title,
    'crop_name': cropTypeName ?? cropName,
    'farm_name': farmName,
    'batch_number': batchNumber,
    'price_per_kg': pricePerKg,
    'available_stock_kg': availableStockKg,
    'is_active': isActive,
    'image_url': imageUrl,
    'stage_photos': stagePhotos.map((e) => e.toJson()).toList(),
  };
}
