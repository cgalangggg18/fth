class FarmerOrderModel {
  final String orderId;
  final String cropName;
  final String farmName;
  final String? buyerId;
  final String? buyerName;
  final double quantityKg;
  final double totalPayment;
  final String reservationStatus; // reserved, cancelled, delivered
  final String deliveryStatus; // not_assigned, awaiting_trip, planned, in_transit, completed
  final String? deliveryDate;
  final String createdAt;

  FarmerOrderModel({
    required this.orderId,
    required this.cropName,
    required this.farmName,
    this.buyerId,
    this.buyerName,
    required this.quantityKg,
    required this.totalPayment,
    required this.reservationStatus,
    required this.deliveryStatus,
    this.deliveryDate,
    required this.createdAt,
  });

  String get deliveryStatusLabel {
    switch (deliveryStatus.toLowerCase()) {
      case 'not_assigned':
        return 'No delivery yet';
      case 'awaiting_trip':
        return 'Awaiting Trip';
      case 'planned':
        return 'Trip Planned';
      case 'in_transit':
        return 'In Transit';
      case 'completed':
      case 'delivered':
        return 'Delivered / Completed';
      default:
        return 'No delivery yet';
    }
  }

  factory FarmerOrderModel.fromJson(Map<String, dynamic> json) {
    double parseNum(dynamic value) {
      if (value == null) return 0.0;
      if (value is num) return value.toDouble();
      if (value is String) {
        return double.tryParse(value.replaceAll(RegExp(r'[^\d.]'), '')) ?? 0.0;
      }
      return 0.0;
    }

    String extractedCropName = json['crop_name']?.toString() ?? json['crop']?.toString() ?? 'Farm Produce';
    double extractedQty = parseNum(json['quantity_kg'] ?? json['quantity']);

    // Handle nested items array if present
    if (json['items'] is List && (json['items'] as List).isNotEmpty) {
      final firstItem = Map<String, dynamic>.from((json['items'] as List).first);
      if (firstItem['crop_name'] != null) extractedCropName = firstItem['crop_name'].toString();
      if (firstItem['quantity_kg'] != null) extractedQty = parseNum(firstItem['quantity_kg']);
    }

    return FarmerOrderModel(
      orderId: (json['order_id'] ?? json['id'] ?? '').toString(),
      cropName: extractedCropName,
      farmName: json['farm_name']?.toString() ?? json['farm']?.toString() ?? 'My Farm',
      buyerId: (json['buyer_id'] ?? json['buyer']?['id'] ?? json['user_id'])?.toString(),
      buyerName: json['buyer_name']?.toString() ?? json['buyer']?['name'] ?? json['buyer']?['business_name'] ?? 'Commercial Buyer',
      quantityKg: extractedQty,
      totalPayment: parseNum(json['total_payment'] ?? json['total_amount'] ?? json['price']),
      reservationStatus: json['reservation_status']?.toString() ?? json['status']?.toString() ?? 'reserved',
      deliveryStatus: json['delivery_status']?.toString() ?? json['trip_status']?.toString() ?? 'not_assigned',
      deliveryDate: json['delivery_date']?.toString(),
      createdAt: json['created_at']?.toString() ?? json['date']?.toString() ?? 'Today',
    );
  }
}
