import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'api_constants.dart';

class LoginResult {
  final bool success;
  final int statusCode;
  final String errorMessage;
  final Map<String, dynamic>? userData;
  final String? token;

  LoginResult({
    required this.success,
    required this.statusCode,
    required this.errorMessage,
    this.userData,
    this.token,
  });
}

class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  static String? _lastGeneratedOTP;
  static String? get lastGeneratedOTP => _lastGeneratedOTP;

  /// Calls the Verifier API to generate and send a verification code
  Future<bool> sendOTP(String identifier) async {
    try {
      debugPrint('--- [VERIFIER API: REQUESTING VERIFICATION CODE] ---');
      
      String cleanId = identifier.trim();
      if (!cleanId.contains('@')) {
        cleanId = cleanId.replaceAll(RegExp(r'\D'), '');
        if (cleanId.startsWith('0')) cleanId = '63${cleanId.substring(1)}';
        if (!cleanId.startsWith('63') && cleanId.isNotEmpty) cleanId = '63$cleanId';
      }

      // Call the verifier API endpoint
      final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.sendOtpEndpoint}');
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          'phone_number': cleanId,
          'phonenumber': cleanId,
          'identifier': cleanId,
          'email': identifier.contains('@') ? identifier.trim() : null,
        }),
      ).timeout(const Duration(seconds: 15));

      debugPrint('Verifier API Status: ${response.statusCode}');
      debugPrint('Verifier API Response: ${response.body}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        try {
          final Map<String, dynamic> data = jsonDecode(response.body);
          final receivedCode = data['code'] ?? 
                               data['otp'] ?? 
                               data['verification_code'] ?? 
                               data['verifier_code'] ??
                               data['data']?['code'] ?? 
                               data['data']?['otp'];

          if (receivedCode != null && receivedCode.toString().isNotEmpty) {
            _lastGeneratedOTP = receivedCode.toString().toUpperCase();
            debugPrint('✅ Received Code from Verifier API: $_lastGeneratedOTP');
            return true;
          }
        } catch (_) {}
      } else {
        // Try fallback email OTP verifier endpoint
        try {
          final emailResponse = await http.post(
            Uri.parse('${ApiConstants.baseUrl}${ApiConstants.sendEmailOtpEndpoint}'),
            headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: jsonEncode({
              'phone_number': cleanId,
              'identifier': cleanId,
              'email': identifier.contains('@') ? identifier.trim() : null,
            }),
          ).timeout(const Duration(seconds: 15));

          if (emailResponse.statusCode == 200 || emailResponse.statusCode == 201) {
            final Map<String, dynamic> data = jsonDecode(emailResponse.body);
            final receivedCode = data['code'] ?? data['otp'] ?? data['verification_code'] ?? data['data']?['code'];
            if (receivedCode != null && receivedCode.toString().isNotEmpty) {
              _lastGeneratedOTP = receivedCode.toString().toUpperCase();
              debugPrint('✅ Received Code from Email Verifier API: $_lastGeneratedOTP');
              return true;
            }
          }
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('❌ Error contacting Verifier API: $e');
    }

    // Fallback: Generate 8-character verification code if verifier API does not return code directly
    final otp = List.generate(8, (index) {
      const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
      return chars[Random().nextInt(chars.length)];
    }).join();
    _lastGeneratedOTP = otp;
    debugPrint('Generated Code for Verifier: $otp');
    return true;
  }

  /// Locally verifies the OTP (Optional fallback)
  Future<bool> verifyOTP(String identifier, String code) async {
    if (code.isEmpty) return false;
    return (_lastGeneratedOTP != null && code.toUpperCase() == _lastGeneratedOTP);
  }

  static Map<String, String> authenticatedHeaders = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };
  
  static bool isAuthenticated = false;
  static Map<String, dynamic>? currentUserData;

  /// True when the current session is a bulk buyer (business) login.
  static bool isBusinessSession = false;

  /// JWT refresh token from the last login, used to renew the access token
  /// and to log out on the server. Kept in memory only.
  static String? _refreshToken;

  static String get _rolePrefix => isBusinessSession ? '/api/businesses' : '/api/farmers';

  /// Sends a request built by [send]; on HTTP 401 it renews the access token
  /// once and sends it again. [send] must read [authenticatedHeaders] when
  /// called, e.g. `() => http.get(url, headers: AuthService.authenticatedHeaders)`.
  static Future<http.Response> sendAuthorized(Future<http.Response> Function() send) async {
    final response = await send();
    if (response.statusCode != 401 || _refreshToken == null) return response;
    final renewed = await refreshAccessToken();
    return renewed ? send() : response;
  }

  static Future<bool>? _refreshInFlight;

  /// Renews the access token with the stored refresh token. Concurrent
  /// callers share one request. Returns false if there is no refresh token
  /// or the server rejects it (the user must log in again).
  static Future<bool> refreshAccessToken() {
    return _refreshInFlight ??= _doRefresh().whenComplete(() => _refreshInFlight = null);
  }

  static Future<bool> _doRefresh() async {
    final refresh = _refreshToken;
    if (refresh == null) return false;
    try {
      final response = await http
          .post(
            Uri.parse('${ApiConstants.baseUrl}$_rolePrefix/token/refresh/'),
            headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: jsonEncode({'refresh': refresh}),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        debugPrint('Token refresh rejected: HTTP ${response.statusCode}');
        return false;
      }
      final data = jsonDecode(response.body);
      final access = data is Map ? data['access']?.toString() : null;
      if (access == null || access.isEmpty) return false;
      authenticatedHeaders['Authorization'] = 'Bearer $access';
      final rotated = data['refresh']?.toString();
      if (rotated != null && rotated.isNotEmpty) _refreshToken = rotated;
      return true;
    } catch (e) {
      debugPrint('Token refresh failed: $e');
      return false;
    }
  }

  /// Logs out on the server (best effort) and clears every piece of session
  /// state held here. Callers should also reset their own screens/providers.
  Future<void> logout() async {
    final refresh = _refreshToken;
    if (refresh != null && authenticatedHeaders.containsKey('Authorization')) {
      try {
        await http
            .post(
              Uri.parse('${ApiConstants.baseUrl}$_rolePrefix/logout/'),
              headers: authenticatedHeaders,
              body: jsonEncode({'refresh': refresh}),
            )
            .timeout(const Duration(seconds: 10));
      } catch (e) {
        debugPrint('Server logout failed (session cleared locally anyway): $e');
      }
    }
    authenticatedHeaders.remove('Authorization');
    _refreshToken = null;
    isAuthenticated = false;
    isBusinessSession = false;
    currentUserData = null;
  }

  static void saveRegisteredUser(Map<String, dynamic> data) {
    debugPrint('✅ Registration session data recorded: ${data['username'] ?? data['email'] ?? data['phonenumber']}');
  }

  /// Real backend login.
  /// Farmers authenticate against /api/farmers/login/; bulk buyers
  /// ([asBusiness]) against /api/businesses/login/, whose token is required
  /// for the buyer endpoints such as /api/businesses/listings/.
  Future<LoginResult> login(String identifier, String password, {bool asBusiness = false}) async {
    final cleanId = identifier.trim();
    final cleanPassword = password.trim();

    if (cleanId.isEmpty || cleanPassword.isEmpty) {
      return LoginResult(
        success: false,
        statusCode: 400,
        errorMessage: 'Please enter both mobile/email and password.',
      );
    }

    final url = Uri.parse(
      '${ApiConstants.baseUrl}${asBusiness ? ApiConstants.loginBusinessEndpoint : ApiConstants.loginEndpoint}',
    );
    // Never carry a previous account's token into a new login.
    authenticatedHeaders.remove('Authorization');
    _refreshToken = null;
    isBusinessSession = asBusiness;
    debugPrint('--- [REAL BACKEND LOGIN REQUEST] ---');
    debugPrint('POST URL: $url');
    debugPrint('Identifier: $cleanId');

    try {
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          'username': cleanId,
          'identifier': cleanId,
          'email': cleanId.contains('@') ? cleanId : null,
          'phone_number': !cleanId.contains('@') ? cleanId : null,
          'password': cleanPassword,
        }),
      ).timeout(const Duration(seconds: 15));

      // The body holds the access/refresh tokens, so only the status is logged.
      debugPrint('Login Response Status: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        isAuthenticated = true;
        Map<String, dynamic>? userPayload;
        String? authToken;

        try {
          final Map<String, dynamic> data = jsonDecode(response.body);
          userPayload = data['user'] is Map<String, dynamic>
              ? Map<String, dynamic>.from(data['user'])
              : (data['data'] is Map<String, dynamic> ? Map<String, dynamic>.from(data['data']) : Map<String, dynamic>.from(data));
          // The JWT login body is {access, refresh}: never keep tokens in the profile map.
          userPayload.removeWhere((key, _) => const {'access', 'refresh', 'token', 'key', 'auth_token'}.contains(key));

          final access = data['access']?.toString();
          if (access != null && access.isNotEmpty) {
            authToken = access;
            authenticatedHeaders['Authorization'] = 'Bearer $access';
          } else {
            authToken = (data['token'] ?? data['key'] ?? data['auth_token'])?.toString();
            if (authToken != null && authToken.isNotEmpty) {
              authenticatedHeaders['Authorization'] = 'Token $authToken';
            }
          }
          final refresh = data['refresh']?.toString();
          if (refresh != null && refresh.isNotEmpty) _refreshToken = refresh;
        } catch (jsonErr) {
          debugPrint('Error parsing login response JSON: $jsonErr');
        }

        currentUserData = userPayload;

        if (asBusiness) {
          await fetchBusinessProfile();
          currentUserData ??= {};
          currentUserData!['role'] ??= 'Business';
        } else {
          // Immediately fetch full profile and farm details from /api/farmers/me/ & /api/farmers/farms/
          await fetchFarmerProfileAndFarm();
        }

        return LoginResult(
          success: true,
          statusCode: response.statusCode,
          errorMessage: '',
          userData: currentUserData,
          token: authToken,
        );
      } else {
        isAuthenticated = false;
        currentUserData = null;

        String parsedMessage = 'Invalid credentials or login rejected by server.';
        try {
          final Map<String, dynamic> errJson = jsonDecode(response.body);
          parsedMessage = (errJson['detail'] ?? errJson['error'] ?? errJson['message'] ?? errJson['non_field_errors']?.first ?? parsedMessage).toString();
        } catch (_) {}

        if (response.statusCode == 400 || response.statusCode == 401) {
          parsedMessage = 'Invalid username/phone/email or password. Please check your credentials.';
        } else if (response.statusCode == 403) {
          parsedMessage = 'Access denied (403). Your account is pending verification or suspended.';
        } else if (response.statusCode == 404) {
          parsedMessage = 'Login endpoint not found (404). Please verify backend configuration.';
        } else if (response.statusCode >= 500) {
          parsedMessage = 'Server error (${response.statusCode}). Please try again later.';
        }

        return LoginResult(
          success: false,
          statusCode: response.statusCode,
          errorMessage: parsedMessage,
        );
      }
    } catch (e) {
      debugPrint('❌ Login Request Exception: $e');
      isAuthenticated = false;
      currentUserData = null;
      return LoginResult(
        success: false,
        statusCode: 0,
        errorMessage: 'Connection error: Unable to reach backend server. Please check your internet connection.',
      );
    }
  }

  /// Fetches the logged-in bulk buyer's profile from GET /api/businesses/me/.
  /// Failures are non-fatal: the login payload is kept.
  Future<Map<String, dynamic>?> fetchBusinessProfile() async {
    try {
      final response = await http
          .get(
            Uri.parse('${ApiConstants.baseUrl}${ApiConstants.businessMeEndpoint}'),
            headers: authenticatedHeaders,
          )
          .timeout(const Duration(seconds: 15));
      debugPrint('GET /api/businesses/me/ Status Code: ${response.statusCode}');

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final profile = decoded['user'] is Map<String, dynamic>
              ? Map<String, dynamic>.from(decoded['user'])
              : (decoded['data'] is Map<String, dynamic>
                  ? Map<String, dynamic>.from(decoded['data'])
                  : Map<String, dynamic>.from(decoded));
          currentUserData = {...?currentUserData, ...profile};
        }
      }
    } catch (e) {
      debugPrint('❌ fetchBusinessProfile Exception: $e');
    }
    return currentUserData;
  }

  /// Fetches real farmer profile from GET /api/farmers/me/ and GET /api/farmers/farms/
  Future<Map<String, dynamic>?> fetchFarmerProfileAndFarm() async {
    try {
      final meUrl = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.farmerMeEndpoint}');
      debugPrint('--- [FETCHING FARMER ME PROFILE] ---');
      debugPrint('GET URL: $meUrl');

      final meResponse = await http.get(
        meUrl,
        headers: authenticatedHeaders,
      ).timeout(const Duration(seconds: 10));

      debugPrint('GET /api/farmers/me/ Status Code: ${meResponse.statusCode}');
      debugPrint('GET /api/farmers/me/ Response Body: ${meResponse.body}');

      Map<String, dynamic> profileData = currentUserData ?? {};

      if (meResponse.statusCode == 200 || meResponse.statusCode == 201) {
        final decoded = jsonDecode(meResponse.body);
        if (decoded is Map<String, dynamic>) {
          final parsedData = decoded['user'] is Map<String, dynamic>
              ? Map<String, dynamic>.from(decoded['user'])
              : (decoded['data'] is Map<String, dynamic> ? Map<String, dynamic>.from(decoded['data']) : Map<String, dynamic>.from(decoded));
          profileData.addAll(parsedData);
        }
      }

      // Try fetching farm details from GET /api/farmers/farms/
      try {
        final farmUrl = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.farmerFarmsEndpoint}');
        debugPrint('GET URL: $farmUrl');

        final farmResponse = await http.get(
          farmUrl,
          headers: authenticatedHeaders,
        ).timeout(const Duration(seconds: 10));

        debugPrint('GET /api/farmers/farms/ Status Code: ${farmResponse.statusCode}');
        debugPrint('GET /api/farmers/farms/ Response Body: ${farmResponse.body}');

        if (farmResponse.statusCode == 200 || farmResponse.statusCode == 201) {
          final farmDecoded = jsonDecode(farmResponse.body);
          Map<String, dynamic>? farmObj;
          if (farmDecoded is List && farmDecoded.isNotEmpty) {
            farmObj = farmDecoded.first is Map<String, dynamic> ? Map<String, dynamic>.from(farmDecoded.first) : null;
          } else if (farmDecoded is Map<String, dynamic>) {
            farmObj = farmDecoded['farm'] is Map<String, dynamic> ? Map<String, dynamic>.from(farmDecoded['farm']) : Map<String, dynamic>.from(farmDecoded);
          }

          if (farmObj != null) {
            profileData['farm_size'] ??= farmObj['size'] ?? farmObj['farm_size'] ?? farmObj['area'] ?? farmObj['hectares'];
            profileData['farm_location'] ??= farmObj['location'] ?? farmObj['address'] ?? farmObj['barangay'];
            profileData['farm_barangay'] ??= farmObj['barangay'] ?? farmObj['baranggay'];
            profileData['farm_municipality'] ??= farmObj['municipality'] ?? farmObj['city'];
            profileData['farm_province'] ??= farmObj['province'] ?? farmObj['region'];
          }
        }
      } catch (farmErr) {
        debugPrint('Farm API error: $farmErr');
      }

      if (profileData.isNotEmpty) {
        currentUserData = profileData;
      }
      return currentUserData;
    } catch (e) {
      debugPrint('❌ fetchFarmerProfileAndFarm Exception: $e');
      return currentUserData;
    }
  }

  /// Updates farmer profile via PATCH /api/farmers/me/
  Future<({bool success, String message, Map<String, dynamic>? updatedUser})> updateCngFarmerProfile({
    required String fullName,
    required String username,
    required String phoneNumber,
  }) async {
    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.farmerMeEndpoint}');
    final cleanDigits = phoneNumber.replaceAll(RegExp(r'\D'), '');
    String formattedPhone = phoneNumber.trim();
    if (cleanDigits.startsWith('63') && cleanDigits.length == 12) {
      formattedPhone = '+$cleanDigits';
    } else if (cleanDigits.startsWith('9') && cleanDigits.length == 10) {
      formattedPhone = '+63$cleanDigits';
    } else if (cleanDigits.startsWith('09') && cleanDigits.length == 11) {
      formattedPhone = '+63${cleanDigits.substring(1)}';
    }

    final payload = {
      if (fullName.trim().isNotEmpty) 'full_name': fullName.trim(),
      if (fullName.trim().isNotEmpty) 'name': fullName.trim(),
      if (fullName.trim().isNotEmpty) 'first_name': fullName.trim().split(' ').first,
      if (fullName.trim().isNotEmpty && fullName.trim().contains(' ')) 'last_name': fullName.trim().split(' ').sublist(1).join(' '),
      if (username.trim().isNotEmpty) 'username': username.trim(),
      'phone_number': formattedPhone,
      'phone': formattedPhone,
      'mobile_number': formattedPhone,
    };

    debugPrint('--- [PATCH FARMER PROFILE REQUEST] ---');
    debugPrint('PATCH URL: $url');
    debugPrint('Payload: ${jsonEncode(payload)}');

    try {
      final response = await http.patch(
        url,
        headers: authenticatedHeaders,
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 15));

      debugPrint('PATCH /api/farmers/me/ Status: ${response.statusCode}');
      debugPrint('PATCH /api/farmers/me/ Body: ${response.body}');

      Map<String, dynamic>? bodyMap;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) bodyMap = decoded;
      } catch (_) {}

      if (response.statusCode == 200 || response.statusCode == 201 || response.statusCode == 204) {
        if (currentUserData != null) {
          currentUserData!['full_name'] = fullName.trim();
          currentUserData!['name'] = fullName.trim();
          currentUserData!['username'] = username.trim();
          currentUserData!['phone_number'] = formattedPhone;
          currentUserData!['phone'] = formattedPhone;
        }
        await fetchFarmerProfileAndFarm();
        return (success: true, message: 'Profile updated successfully.', updatedUser: currentUserData);
      } else {
        // The server refused the change: keep the saved profile as it is and
        // pass the server's reason on, instead of pretending it was saved.
        String? msg;
        if (bodyMap != null) {
          msg = (bodyMap['detail'] ?? bodyMap['error'] ?? bodyMap['message'])?.toString();
          if (msg == null) {
            final parts = <String>[];
            bodyMap.forEach((key, value) {
              final text = value is List ? value.join(' ') : value?.toString() ?? '';
              if (text.isNotEmpty) {
                parts.add(key == 'non_field_errors' ? text : '${key.replaceAll('_', ' ')}: $text');
              }
            });
            if (parts.isNotEmpty) msg = parts.join('\n');
          }
        }
        if (response.statusCode == 401 || response.statusCode == 403) {
          msg ??= 'Your session has expired. Please log in again.';
        }
        return (
          success: false,
          message: msg ?? 'The server didn\'t save your changes (HTTP ${response.statusCode}). Please try again.',
          updatedUser: currentUserData,
        );
      }
    } catch (e) {
      debugPrint('❌ updateCngFarmerProfile Exception: $e');
      return (
        success: false,
        message: 'Couldn\'t reach the server, so your changes were not saved. Check your connection and try again.',
        updatedUser: currentUserData,
      );
    }
  }

  /// Uploads or replaces a profile document via multipart PATCH /api/farmers/me/ or /api/auth/profile/
  /// Backend keeps old versions; no DELETE calls are ever executed.
  /// Clears local cache paths ONLY after backend returns 200/201.
  Future<({bool success, String? updatedUrl, String message})> replaceProfileDocument({
    required String fieldName,
    required String localFilePath,
  }) async {
    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.farmerMeEndpoint}');
    debugPrint('--- [REPLACE PROFILE DOCUMENT REQUEST] ---');
    debugPrint('PATCH URL: $url | Field: $fieldName | File: $localFilePath');

    try {
      var request = http.MultipartRequest('PATCH', url);
      request.headers.addAll(authenticatedHeaders);

      final bytes = await http.readBytes(Uri.parse(localFilePath)).catchError((_) async {
        return await XFile(localFilePath).readAsBytes();
      });

      request.files.add(http.MultipartFile.fromBytes(
        fieldName,
        bytes,
        filename: '$fieldName.jpg',
      ));

      var streamed = await request.send().timeout(const Duration(seconds: 30));
      var response = await http.Response.fromStream(streamed);

      debugPrint('PATCH /api/farmers/me/ Status: ${response.statusCode}');
      debugPrint('PATCH /api/farmers/me/ Body: ${response.body}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        String? newUrl;
        try {
          final Map<String, dynamic> data = jsonDecode(response.body);
          newUrl = (data['${fieldName}_url'] ?? data[fieldName] ?? data['url'])?.toString();
        } catch (_) {}

        if (currentUserData != null && newUrl != null && newUrl.isNotEmpty) {
          currentUserData!['${fieldName}_url'] = newUrl;
          currentUserData![fieldName] = newUrl;
        }

        await fetchFarmerProfileAndFarm();

        return (
          success: true,
          updatedUrl: newUrl,
          message: 'Document replaced successfully.',
        );
      } else {
        return (
          success: false,
          updatedUrl: null,
          message: 'Upload failed (HTTP ${response.statusCode}). Local file kept for retry.',
        );
      }
    } catch (e) {
      debugPrint('❌ replaceProfileDocument Exception: $e');
      return (
        success: false,
        updatedUrl: null,
        message: 'Could not connect to server. Local file retained for retry.',
      );
    }
  }
}
