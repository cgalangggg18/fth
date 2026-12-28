class ApiConstants {
  // Clean backend URL
  static const String baseUrl = 'https://fth-backend-f4y4.onrender.com';
  
  // Auth routes
  static const String loginEndpoint = '/api/farmers/login/';
  static const String loginBusinessEndpoint = '/api/businesses/login/';
  // Logistics companies are "Movers" on the server; /api/movers/ is the
  // old, deprecated name of the same routes.
  static const String loginLogisticsEndpoint = '/api/movers/login/';
  static const String logisticsMeEndpoint = '/api/movers/me/';
  static const String verifyLogisticsCodeEndpoint = '/api/movers/verify-code/';
  static const String logisticsCodeRequestsEndpoint = '/api/movers/code-requests/';
  static const String businessMeEndpoint = '/api/businesses/me/';
  // Buyer-facing feed of farmer listings (crop + calendar). Needs a business token.
  // v3 feed: also has Preorder listings, farmer_delivers and farm_area.
  static const String businessListingsEndpoint = '/api/businesses/v3/listings/';

  /// Buyer view of one verified farmer: `GET /api/businesses/farmers/<id>/`
  static String businessFarmerProfileEndpoint(String farmerId) =>
      '/api/businesses/farmers/${Uri.encodeComponent(farmerId)}/';
  static const String farmerMeEndpoint = '/api/farmers/me/';

  // The backend's Region III address list (the same files its address check
  // reads), used for the buyer registration dropdowns.
  static const String region3LocationsPath = '/static/dashboard/region3_locations.json';
  static const String region3PostalCodesPath = '/static/dashboard/region3_postal_codes.json';

  // Verification & Registration V1 (logistics only)
  static const String verifyMailboxEndpoint = '/api/farmers/verify-code/';
  // Bulk buyer (business) codes are issued per business request and are only
  // recognised by this endpoint, not by /api/farmers/verify-code/.
  static const String verifyBusinessCodeEndpoint = '/api/businesses/verify-code/';

  // Asking the FTH team for a new mailed code. Both always answer 202.
  // Farmers send {phone_number, first_name, last_name, purpose}; buyers send
  // {username, password}.
  static const String farmerCodeRequestsEndpoint = '/api/farmers/code-requests/';
  static const String businessCodeRequestsEndpoint = '/api/businesses/code-requests/';
  // Forgot password (farmers): {phone_number, verification_code} -> {access, refresh}
  static const String farmerRecoverEndpoint = '/api/farmers/recover/';

  // V2 Presigned Upload & Registration Endpoints
  static const String farmerV2UploadUrlsEndpoint = '/api/farmers/v2/register/upload-urls/';
  static const String businessV2UploadUrlsEndpoint = '/api/businesses/v2/register/upload-urls/';
  static const String farmerV2RegisterEndpoint = '/api/farmers/v2/register/';
  static const String businessV2RegisterEndpoint = '/api/businesses/v2/register/';
  static const String moverV2UploadUrlsEndpoint = '/api/movers/v2/register/upload-urls/';
  static const String moverV2RegisterEndpoint = '/api/movers/v2/register/';
  static const String moverV2ReapplyEndpoint = '/api/movers/v2/reapply/';

  // Old (V1) registration, used only by PhoneCheck to ask whether a mobile
  // number already has an account. Never used to register.
  static const String farmerV1RegisterEndpoint = '/api/farmers/register/';
  static const String businessV1RegisterEndpoint = '/api/businesses/register/';
  static const String moverV1RegisterEndpoint = '/api/movers/register/';

  // Farmers Crops & Listings routes from backend resolver
  static const String cropTypesEndpoint = '/api/farmers/crop-types/';
  static const String cropsEndpoint = '/api/farmers/crops/';
  static const String listingsEndpoint = '/api/farmers/listings/';
  static const String farmerFarmsEndpoint = '/api/farmers/farms/';
}
