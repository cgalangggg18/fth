import '../utils/crop_icons.dart';
import 'buyer_marketplace_models.dart';

class FarmerListingModel {
  final String listingId;
  final String? cropId;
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
  String get cropEmoji => CropIcons.cropEmojiFor(cropName);

  factory FarmerListingModel.fromJson(Map<String, dynamic> json) {
    double parseNum(dynamic value) {
      if (value == null) return 0.0;
      if (value is num) return value.toDouble();
      if (value is String) {
        return double.tryParse(value.replaceAll(RegExp(r'[^\d.]'), '')) ?? 0.0;
      }
      return 0.0;
    }

    List<StagePhoto> photos = [];
    if (json['stage_photos'] is List) {
      photos = (json['stage_photos'] as List)
          .map((item) => StagePhoto.fromJson(Map<String, dynamic>.from(item)))
          .toList();
    }

    return FarmerListingModel(
      listingId: (json['listing_id'] ?? json['id'] ?? '').toString(),
      cropId: json['crop_id']?.toString() ?? json['crop']?.toString(),
      title: json['title']?.toString() ?? json['crop_name']?.toString() ?? 'Farm Produce Listing',
      cropName: json['crop_name']?.toString() ?? json['title']?.toString() ?? 'Produce',
      farmName: json['farm_name']?.toString() ?? json['farm']?.toString() ?? 'My Farm',
      batchNumber: json['batch_number']?.toString(),
      pricePerKg: parseNum(json['price_per_kg'] ?? json['price']),
      availableStockKg: parseNum(json['available_stock_kg'] ?? json['stock_quantity'] ?? json['stock']),
      isActive: json['is_active'] == true || json['is_active']?.toString().toLowerCase() == 'true',
      imageUrl: json['image_url']?.toString() ?? json['image']?.toString(),
      stagePhotos: photos,
    );
  }

  Map<String, dynamic> toJson() => {
    'listing_id': listingId,
    'crop_id': cropId,
    'title': title,
    'crop_name': cropName,
    'farm_name': farmName,
    'batch_number': batchNumber,
    'price_per_kg': pricePerKg,
    'available_stock_kg': availableStockKg,
    'is_active': isActive,
    'image_url': imageUrl,
  };
}
