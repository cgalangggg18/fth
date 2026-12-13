class ApiConstants {
  // Clean backend URL
  static const String baseUrl = 'https://fth-backend-f4y4.onrender.com';
  
  // Auth routes
  static const String loginEndpoint = '/api/farmers/login/';
  static const String loginBusinessEndpoint = '/api/businesses/login/';
  static const String businessMeEndpoint = '/api/businesses/me/';
  // Buyer-facing feed of farmer listings (crop + calendar). Needs a business token.
  static const String businessListingsEndpoint = '/api/businesses/listings/';

  /// Buyer view of one verified farmer: `GET /api/businesses/farmers/<id>/`
  static String businessFarmerProfileEndpoint(String farmerId) =>
      '/api/businesses/farmers/${Uri.encodeComponent(farmerId)}/';
  static const String farmerMeEndpoint = '/api/farmers/me/';

  // The backend's Region III address list (the same files its address check
  // reads), used for the buyer registration dropdowns.
  static const String region3LocationsPath = '/static/dashboard/region3_locations.json';
  static const String region3PostalCodesPath = '/static/dashboard/region3_postal_codes.json';
  static const String refreshTokenEndpoint = '/api/farmers/token/refresh/';
  
  // Verification & Registration V1
  static const String sendOtpEndpoint = '/api/auth/send-otp/';
  static const String verifyOtpEndpoint = '/api/auth/verify-otp/';
  static const String registerFarmerEndpoint = '/api/register/';
  static const String registerLogisticsEndpoint = '/api/register/';
  static const String registerBulkBuyerEndpoint = '/api/register/';
  static const String registerBusinessEndpoint = '/api/businesses/register/';
  static const String verifyMailboxEndpoint = '/api/verify-code/';
  // Bulk buyer (business) codes are issued per business request and are only
  // recognised by this endpoint, not by /api/verify-code/.
  static const String verifyBusinessCodeEndpoint = '/api/businesses/verify-code/';
  static const String sendEmailOtpEndpoint = '/api/auth/send-email-otp/';

  // V2 Presigned Upload & Registration Endpoints
  static const String farmerV2UploadUrlsEndpoint = '/api/farmers/v2/register/upload-urls/';
  static const String businessV2UploadUrlsEndpoint = '/api/businesses/v2/register/upload-urls/';
  static const String farmerV2RegisterEndpoint = '/api/farmers/v2/register/';
  static const String businessV2RegisterEndpoint = '/api/businesses/v2/register/';
  static const String farmerVerifyCodeEndpoint = '/api/farmers/verify-code/';
  static const String businessVerifyCodeEndpoint = '/api/businesses/verify-code/';

  // Farmers Crops & Listings routes from backend resolver
  static const String cropTypesEndpoint = '/api/farmers/crop-types/';
  static const String cropsEndpoint = '/api/farmers/crops/';
  static const String listingsEndpoint = '/api/farmers/listings/';
  static const String farmerFarmsEndpoint = '/api/farmers/farms/';
}
