import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/buyer_farmer_profile.dart';
import 'api_constants.dart';
import 'auth_service.dart';
import 'crop_service.dart';

/// Buyer view of a farmer's public profile.
class BuyerFarmerService {
  BuyerFarmerService._();

  /// True once the server showed it has no farmer profile route at all (a
  /// 404/405 that is not a JSON answer). Until the app restarts, profiles are
  /// then built from the listings without asking again, so the feed and the
  /// farmer pages don't wait for one failing request per farmer.
  static bool _endpointMissing = false;

  /// `GET /api/businesses/farmers/<id>/` (business login).
  ///
  /// Returns null when the server does not have this route, so the screen can
  /// build the profile from the listings instead. Throws
  /// [MarketplaceException] when the farmer can't be shown (removed, not
  /// verified, or blocked either way), the login has expired or the server
  /// cannot be reached.
  static Future<FarmerPublicProfile?> loadProfile(String farmerId) async {
    if (_endpointMissing) return null;
    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.businessFarmerProfileEndpoint(farmerId)}');
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http.get(url, headers: AuthService.authenticatedHeaders).timeout(const Duration(seconds: 30)),
      );
    } catch (e) {
      debugPrint('❌ [FarmerProfile] request for farmer $farmerId failed: $e');
      throw const MarketplaceException("Could not reach the server. Check your connection and try again.");
    }

    debugPrint('[FarmerProfile] GET $url -> ${response.statusCode}');
    CropService.debugPrintLong('[FarmerProfile] raw farmer $farmerId', response.body);

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const MarketplaceException(
        'Your session has expired. Please log in again as a bulk buyer.',
        needsLogin: true,
      );
    }
    // 404: unknown/unverified farmer, or a server without this endpoint.
    // 405: the route is missing and caught by another view.
    if (response.statusCode == 404 || response.statusCode == 405) {
      // A real "farmer not found" from this route is JSON ({"detail": ...});
      // a missing route is Django's HTML "Not Found" page (or a 405).
      var isJson = false;
      try {
        isJson = jsonDecode(utf8.decode(response.bodyBytes)) is Map;
      } catch (_) {
        isJson = false;
      }
      if (response.statusCode == 405 || !isJson) {
        _endpointMissing = true;
        debugPrint('[FarmerProfile] the server has no farmer profile route; using the listings from now on');
      }
      if (isJson && response.statusCode == 404) {
        throw const MarketplaceException('This farmer isn\'t available right now.');
      }
      return null;
    }
    if (response.statusCode != 200) {
      throw MarketplaceException("Couldn't load this farmer (HTTP ${response.statusCode}).");
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      // e.g. an HTML page from a server that does not know this route.
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    final profile = FarmerPublicProfile.fromJson(farmerId, decoded);
    debugPrint('[FarmerProfile] parsed: name=${profile.name} verified=${profile.isVerified} '
        'location=${profile.location} farms=${profile.farms.length} listings=${profile.listings.length} '
        'keys sent: ${decoded.keys.join(',')}');
    return profile;
  }
}
