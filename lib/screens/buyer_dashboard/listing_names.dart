import '../../services/crop_service.dart';

/// How a marketplace listing is named on buyer screens.
///
/// The crop type ("Onion") is the title, and the farmer's own listing title
/// ("White") becomes a short description under it.
extension BuyerListingNames on CropData {
  /// The crop type for the title ("Onion"). Falls back to the listing title.
  String get buyerTitle {
    final String type = (cropTypeName ?? '').trim();
    if (type.isNotEmpty) return type;
    return name.trim();
  }

  /// The listing title as a description ("White"), or null when it is empty
  /// or says the same thing as [buyerTitle] (ignoring case and spaces).
  String? get buyerDescription {
    final String title = name.trim();
    if (title.isEmpty) return null;
    if (_squash(title) == _squash(buyerTitle)) return null;
    return title;
  }

  /// Who sells it: the farmer's name, else the farm's, else "Verified
  /// farmer" or "Farmer". The app never makes up a name.
  String get buyerSellerName => farmerName ?? farmName ?? (farmerVerified ? 'Verified farmer' : 'Farmer');

  /// One-line name for messages and summaries: "Onion (White)", or just
  /// "Onion" when there is no separate description.
  String get buyerDisplayName {
    final String? description = buyerDescription;
    return description == null ? buyerTitle : '$buyerTitle ($description)';
  }

  /// All the text a buyer can search for, in lower case: crop type, listing
  /// title, farmer, farm, location and batch.
  String get buyerSearchText {
    final List<String?> parts = <String?>[
      cropTypeName,
      name,
      farmerName,
      farmName,
      farmLocation,
      batchNumber,
    ];
    return parts
        .where((String? part) => part != null && part.trim().isNotEmpty)
        .map((String? part) => part!.trim())
        .join(' ')
        .toLowerCase();
  }
}

/// Lower case without any spaces, so "Red  Onion" matches "redonion".
String _squash(String text) => text.toLowerCase().replaceAll(RegExp(r'\s+'), '');
