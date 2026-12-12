import '../utils/crop_icons.dart';

class StagePhoto {
  final String stage;
  final String stageLabel;
  final String? takenOn;
  final String? caption;
  final String? photoUrl;

  StagePhoto({
    required this.stage,
    required this.stageLabel,
    this.takenOn,
    this.caption,
    this.photoUrl,
  });

  factory StagePhoto.fromJson(Map<String, dynamic> json) {
    return StagePhoto(
      stage: json['stage']?.toString() ?? 'growing',
      stageLabel: json['stage_label']?.toString() ?? json['stage']?.toString() ?? 'Growth Stage',
      takenOn: json['taken_on']?.toString(),
      caption: json['caption']?.toString(),
      photoUrl: json['photo_url']?.toString() ?? json['url']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'stage': stage,
    'stage_label': stageLabel,
    'taken_on': takenOn,
    'caption': caption,
    'photo_url': photoUrl,
  };
}

class BuyerListing {
  final String listingId;
  final String title;
  final String cropName;
  final String farmName;
  final String? farmerId;
  final String? calendarId;
  final double pricePerKg;
  final double availableStockKg;
  final String? imageUrl;
  final List<StagePhoto> stagePhotos;

  BuyerListing({
    required this.listingId,
    required this.title,
    required this.cropName,
    required this.farmName,
    this.farmerId,
    this.calendarId,
    required this.pricePerKg,
    required this.availableStockKg,
    this.imageUrl,
    required this.stagePhotos,
  });

  String get cropEmoji => CropIcons.cropEmojiFor(cropName);

  factory BuyerListing.fromJson(Map<String, dynamic> json) {
    // Parse numbers safely from int, double, or String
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

    return BuyerListing(
      listingId: (json['listing_id'] ?? json['id'] ?? '').toString(),
      title: json['title']?.toString() ?? json['crop_name']?.toString() ?? 'Bulk Produce Listing',
      cropName: json['crop_name']?.toString() ?? json['title']?.toString() ?? 'Produce',
      farmName: json['farm_name']?.toString() ?? json['farm']?.toString() ?? 'Verified Farm',
      farmerId: json['farmer_id']?.toString(),
      calendarId: json['calendar_id']?.toString(),
      pricePerKg: parseNum(json['price_per_kg'] ?? json['price']),
      availableStockKg: parseNum(json['available_stock_kg'] ?? json['stock_quantity'] ?? json['stock']),
      imageUrl: json['image_url']?.toString() ?? json['image']?.toString(),
      stagePhotos: photos,
    );
  }

  Map<String, dynamic> toJson() => {
    'listing_id': listingId,
    'title': title,
    'crop_name': cropName,
    'farm_name': farmName,
    'farmer_id': farmerId,
    'calendar_id': calendarId,
    'price_per_kg': pricePerKg,
    'available_stock_kg': availableStockKg,
    'image_url': imageUrl,
    'stage_photos': stagePhotos.map((e) => e.toJson()).toList(),
  };
}

class DeliveryCompany {
  final int id;
  final String name;
  final String? code;
  final String? contactNumber;
  final String? estimatedDays;

  DeliveryCompany({
    required this.id,
    required this.name,
    this.code,
    this.contactNumber,
    this.estimatedDays,
  });

  factory DeliveryCompany.fromJson(Map<String, dynamic> json) {
    return DeliveryCompany(
      id: (json['id'] is int) ? json['id'] as int : int.tryParse(json['id']?.toString() ?? '0') ?? 0,
      name: json['name']?.toString() ?? json['company_name']?.toString() ?? 'Express Delivery',
      code: json['code']?.toString(),
      contactNumber: json['contact_number']?.toString() ?? json['phone']?.toString(),
      estimatedDays: json['estimated_delivery_days']?.toString() ?? json['estimated_days']?.toString() ?? '1-2 days',
    );
  }
}

class BuyerOrder {
  final String orderId;
  final String listingId;
  final String listingTitle;
  final String cropName;
  final double quantityKg;
  final double totalPrice;
  final String reservationStatus; // reserved, cancelled, delivered
  final String? deliveryDate;
  final String? deliveryCompanyName;
  final String? tripId;
  final String createdAt;

  BuyerOrder({
    required this.orderId,
    required this.listingId,
    required this.listingTitle,
    required this.cropName,
    required this.quantityKg,
    required this.totalPrice,
    required this.reservationStatus,
    this.deliveryDate,
    this.deliveryCompanyName,
    this.tripId,
    required this.createdAt,
  });

  bool get canCancel =>
      reservationStatus.toLowerCase() == 'reserved' && (tripId == null || tripId!.isEmpty);

  factory BuyerOrder.fromJson(Map<String, dynamic> json) {
    double parseNum(dynamic value) {
      if (value == null) return 0.0;
      if (value is num) return value.toDouble();
      if (value is String) {
        return double.tryParse(value.replaceAll(RegExp(r'[^\d.]'), '')) ?? 0.0;
      }
      return 0.0;
    }

    return BuyerOrder(
      orderId: (json['order_id'] ?? json['id'] ?? '').toString(),
      listingId: (json['listing_id'] ?? json['listing'] ?? '').toString(),
      listingTitle: json['listing_title']?.toString() ?? json['crop_name']?.toString() ?? 'Bulk Order',
      cropName: json['crop_name']?.toString() ?? json['listing_title']?.toString() ?? 'Produce',
      quantityKg: parseNum(json['quantity_kg'] ?? json['quantity']),
      totalPrice: parseNum(json['total_price'] ?? json['total_amount'] ?? json['price']),
      // MUST use reservation_status (reserved/cancelled/delivered), not order_status
      reservationStatus: json['reservation_status']?.toString() ?? json['status']?.toString() ?? 'reserved',
      deliveryDate: json['delivery_date']?.toString(),
      deliveryCompanyName: json['delivery_company_name']?.toString() ?? json['delivery_company']?.toString(),
      tripId: json['trip_id']?.toString(),
      createdAt: json['created_at']?.toString() ?? json['date']?.toString() ?? 'Just now',
    );
  }
}

class PaginatedResult<T> {
  final int count;
  final String? next;
  final String? previous;
  final List<T> results;

  PaginatedResult({
    required this.count,
    this.next,
    this.previous,
    required this.results,
  });
}
