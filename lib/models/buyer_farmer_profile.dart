import '../services/crop_service.dart';
import '../services/ratings_service.dart' show RatingSummary;
import '../utils/custom_crop.dart';

/// One farm of a farmer, as a buyer may see it (no street or GPS).
class FarmerFarm {
  final String? name;
  final String? location;
  final double? sizeHectares;
  final String? photoUrl;

  const FarmerFarm({this.name, this.location, this.sizeHectares, this.photoUrl});

  bool get isEmpty => name == null && location == null && sizeHectares == null;
}

/// What a bulk buyer can see about a farmer.
///
/// Built from `GET /api/businesses/farmers/<id>/` when the server has it, or
/// from the farmer's listings in the buyer feed otherwise ([fromServer] is
/// false then, and only what the listings carry is known).
class FarmerPublicProfile {
  final String farmerId;
  final String? name;
  final bool isVerified;

  /// Public profile photo. The backend sends none today, so the screen
  /// shows an initials avatar. (The ID photo from sign-up is private and is
  /// never shown to buyers.)
  final String? photoUrl;
  final String? location;
  final List<FarmerFarm> farms;

  /// The farmer's active listings, ready for the cart.
  final List<CropData> listings;
  final bool fromServer;

  /// The profile's own rating summary (null below 3 revealed Ratings).
  final RatingSummary? serverRating;

  const FarmerPublicProfile({
    required this.farmerId,
    this.name,
    this.isVerified = false,
    this.photoUrl,
    this.location,
    this.farms = const [],
    this.listings = const [],
    this.fromServer = false,
    this.serverRating,
  });

  /// The farmer's rating: the profile's own, else the one on their listings.
  RatingSummary? get rating =>
      serverRating ?? listings.map((l) => l.farmerRating).whereType<RatingSummary>().firstOrNull;

  /// The first farm photo, then the first crop photo: used as the cover.
  String? get coverPhotoUrl {
    for (final f in farms) {
      if (f.photoUrl != null) return f.photoUrl;
    }
    for (final l in listings) {
      if (l.photoUrl != null) return l.photoUrl;
    }
    return null;
  }

  /// Total kg the farmer has for sale now.
  double get totalAvailableKg =>
      listings.where((l) => l.hasAvailableKg && l.availableKg > 0).fold(0.0, (sum, l) => sum + l.availableKg);

  /// Distinct crop types for sale ("Peanut", "Rice"). A listing under a
  /// catch-all type ("Other") counts as the crop the farmer typed.
  List<String> get cropTypes {
    final seen = <String>{};
    final out = <String>[];
    for (final l in listings) {
      final t = CustomCrop.displayName(l.cropTypeName, l.name) ?? '';
      if (t.isNotEmpty && seen.add(t.toLowerCase())) out.add(t);
    }
    return out;
  }

  static String? _text(dynamic v) {
    if (v == null || v is Map || v is List) return null;
    final s = v.toString().trim();
    return (s.isEmpty || s == 'null') ? null : s;
  }

  /// Barangay, town and province only (also from a nested "address").
  static String? _place(Map? m) => CropService.publicPlace(m);

  static String? _absolute(String? raw) {
    if (raw == null) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    return CropService.absoluteMediaUrl(raw);
  }

  /// Parses the farmer profile endpoint's body.
  factory FarmerPublicProfile.fromJson(String farmerId, Map<String, dynamic> json) {
    final first = _text(json['first_name']) ?? '';
    final last = _text(json['last_name']) ?? '';
    final joined = '$first $last'.trim();
    final name = _text(json['name'] ?? json['full_name']) ?? (joined.isEmpty ? null : joined);

    final farms = <FarmerFarm>[];
    // "farms": [...], or one "farm": {...} like /api/farmers/me/ sends.
    final rawFarms = json['farms'] ?? (json['farm'] is Map ? [json['farm']] : null);
    if (rawFarms is List) {
      for (final f in rawFarms) {
        if (f is! Map) continue;
        final size = f['farm_size_hectares'];
        farms.add(FarmerFarm(
          name: _text(f['farm_name'] ?? f['name']),
          location: _place(f),
          sizeHectares: size is num ? size.toDouble() : double.tryParse(size?.toString() ?? ''),
          photoUrl: _absolute(_text(f['photo_url'])),
        ));
      }
    }

    // The endpoint only returns verified farmers (404 otherwise), so a
    // missing flag means verified; the backend sends true or 1.
    final rawVerified = json['verified'] ?? json['is_verified'];
    final isVerified = rawVerified == null || rawVerified == true || rawVerified == 1 || '$rawVerified'.toLowerCase() == 'true';

    final listings = <CropData>[];
    final rawListings = json['listings'] ?? json['active_listings'];
    if (rawListings is List) {
      for (final l in rawListings) {
        if (l is! Map) continue;
        final item = Map<String, dynamic>.from(l);
        if (item['is_active'] == false) continue;
        final crop = CropService.parseMarketplaceListing(item);
        // Listings on the profile all belong to this farmer, even if a
        // listing itself leaves the id out.
        crop.farmerId ??= farmerId;
        crop.farmerName ??= name;
        crop.farmerVerified = isVerified;
        listings.add(crop);
      }
    }

    final location = _place(json['location'] is Map ? json['location'] as Map : null) ??
        _place(json['address'] is Map ? json['address'] as Map : null) ??
        (farms.isNotEmpty ? farms.first.location : null);

    return FarmerPublicProfile(
      farmerId: _text(json['farmer_id']) ?? farmerId,
      name: name,
      isVerified: isVerified,
      photoUrl: _absolute(_text(json['photo_url'])),
      location: location,
      farms: farms.where((f) => !f.isEmpty).toList(),
      listings: listings,
      fromServer: true,
      serverRating: RatingSummary.tryParse(json['farmer_rating']),
    );
  }

  /// Best effort from the buyer feed: the farmer's listings, plus whatever
  /// the opening screen already knew ([seed]).
  factory FarmerPublicProfile.fromListings(String farmerId, List<CropData> all, {CropData? seed}) {
    final mine = <CropData>[
      for (final c in all)
        if (c.farmerId == farmerId) c,
    ];
    if (seed != null && !mine.any((c) => c.listingId != null && c.listingId == seed.listingId)) {
      mine.insert(0, seed);
    }

    String? firstOf(String? Function(CropData) pick) {
      for (final c in mine) {
        final v = pick(c);
        if (v != null && v.trim().isNotEmpty) return v;
      }
      return null;
    }

    // One entry per farm name / location seen on the listings.
    final farms = <FarmerFarm>[];
    final seen = <String>{};
    for (final c in mine) {
      if (c.farmName == null && c.farmLocation == null) continue;
      final key = '${c.farmName}|${c.farmLocation}';
      if (!seen.add(key)) continue;
      farms.add(FarmerFarm(name: c.farmName, location: c.farmLocation, photoUrl: c.farmPhotoUrl));
    }

    return FarmerPublicProfile(
      farmerId: farmerId,
      name: firstOf((c) => c.farmerName),
      isVerified: mine.any((c) => c.farmerVerified),
      photoUrl: firstOf((c) => c.farmerPhotoUrl),
      location: firstOf((c) => c.farmLocation),
      farms: farms,
      listings: mine,
      fromServer: false,
    );
  }
}
