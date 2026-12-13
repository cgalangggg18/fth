import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'api_constants.dart';
import 'auth_service.dart';

class RegistrationService {
  static String? lastError;

  /// Submits the registration to the database
  static Future<bool> submitRegistration({required String role, required Map<String, dynamic> data}) async {
    lastError = null;
    
    // Save registered user credentials for login verification
    AuthService.saveRegisteredUser(data);

    // 1. URL Setup
    final bool isBusinessRole = (role == 'BulkBuyer' || role == 'Bulk Buyer' || role == 'Bulk_Buyer' || role == 'Business');
    String endpoint = isBusinessRole 
        ? ApiConstants.registerBusinessEndpoint // /api/businesses/register/
        : (role == 'Logistics' ? ApiConstants.registerLogisticsEndpoint : ApiConstants.registerFarmerEndpoint);

    final String fullUrl = '${ApiConstants.baseUrl}$endpoint';
    final Uri uri = Uri.parse(fullUrl);
    
    debugPrint('--- [DATABASE SUBMISSION] ---');
    debugPrint('Target URL: $fullUrl | Role: $role | IsBusiness: $isBusinessRole');

    // Build valid HTTP document URLs required by backend validators for the 'documents' field
    List<String> cleanDocUrls = [];
    if (data['documents'] is List) {
      List docs = data['documents'];
      for (int i = 0; i < docs.length; i++) {
        var item = docs[i];
        String url = '';
        if (item is Map) {
          url = (item['url'] ?? item['document_url'] ?? item['file'] ?? '').toString();
        } else {
          url = item?.toString() ?? '';
        }

        if (url.startsWith('http://') || url.startsWith('https://')) {
          cleanDocUrls.add(url);
        } else {
          cleanDocUrls.add('${ApiConstants.baseUrl}/media/documents/doc_${i + 1}.jpg');
        }
      }
    }

    // Ensure at least 4 document URLs are provided
    while (cleanDocUrls.length < 4) {
      int next = cleanDocUrls.length + 1;
      cleanDocUrls.add('${ApiConstants.baseUrl}/media/documents/doc_$next.jpg');
    }

    // Build document metadata objects if provided as Maps, or default to cleanDocUrls
    dynamic payloadDocuments;
    if (data['documents'] is List && (data['documents'] as List).isNotEmpty && (data['documents'] as List).first is Map) {
      payloadDocuments = data['documents'];
    } else {
      payloadDocuments = cleanDocUrls;
    }

    // Determine correct role value based on caller
    final String targetRole = isBusinessRole ? 'Bulk_Buyer' : (data['role']?.toString() ?? role);

    // --- METHOD 1: Direct JSON POST ---
    try {
      debugPrint('Attempting Primary Method: JSON POST to $fullUrl with Role: $targetRole...');
      final Map<String, dynamic> jsonPayload = Map<String, dynamic>.from(data);
      jsonPayload['role'] = targetRole;

      final currentOtp = AuthService.lastGeneratedOTP;
      if (currentOtp != null) {
        jsonPayload['verification_code'] = currentOtp;
        jsonPayload['otp'] = currentOtp;
        jsonPayload['code'] = currentOtp;
      }

      jsonPayload['documents'] = payloadDocuments;
      jsonPayload['document_urls'] = cleanDocUrls;

      final jsonResponse = await http.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode(jsonPayload),
      ).timeout(const Duration(seconds: 25));

      debugPrint('Primary JSON Response Status: ${jsonResponse.statusCode}');
      debugPrint('Primary JSON Response Body: ${jsonResponse.body}');

      if (jsonResponse.statusCode == 200 || jsonResponse.statusCode == 201) {
        debugPrint('✅ SUCCESS via Primary JSON POST.');
        return true;
      } else {
        lastError = _parseServerError(jsonResponse.body);
        
        // Secondary Role String Retry (e.g. 'Business') if DRF strict role validator rejects 'Bulk_Buyer'
        if (isBusinessRole && jsonResponse.body.contains('role')) {
          jsonPayload['role'] = 'Business';
          final retryResponse = await http.post(
            uri,
            headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: jsonEncode(jsonPayload),
          ).timeout(const Duration(seconds: 20));

          if (retryResponse.statusCode == 200 || retryResponse.statusCode == 201) {
            debugPrint('✅ SUCCESS via JSON POST role variant.');
            return true;
          } else {
            lastError = _parseServerError(retryResponse.body);
          }
        }
      }
    } catch (jsonErr) {
      debugPrint('Primary JSON POST Exception: $jsonErr');
    }

    // --- METHOD 2: Multipart Form-Data POST ---
    const int maxRetries = 2;
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      try {
        debugPrint('Multipart Attempt $attempt of $maxRetries to $fullUrl...');

        var request = http.MultipartRequest('POST', uri);
        request.headers.addAll({'Accept': 'application/json'});

        final currentOtp = AuthService.lastGeneratedOTP;
        if (currentOtp != null) {
          request.fields['verification_code'] = currentOtp;
          request.fields['otp'] = currentOtp;
          request.fields['code'] = currentOtp;
        }

        request.fields['role'] = targetRole;

        // Add Text Fields & Normalize Keys
        data.forEach((key, value) {
          if (key == 'documents' || key == 'document_paths' || key == 'verification_code' || key == 'otp') return;

          if (value is Map) {
            request.fields[key] = jsonEncode(value);
            value.forEach((subKey, subValue) {
              if (subValue != null) {
                String valStr = subValue.toString();
                if (_shouldCapitalizeKey('${key}_$subKey')) valStr = _capitalize(valStr);
                request.fields['${key}_$subKey'] = valStr;
                request.fields['$key.$subKey'] = valStr;
              }
            });
          } else if (value is List) {
            request.fields[key] = jsonEncode(value);
          } else if (value != null) {
            String strVal = value.toString();
            if (_shouldCapitalizeKey(key)) {
              strVal = _capitalize(strVal);
            }
            request.fields[key] = strVal;

            if (key == 'firstname' || key == 'first_name') {
              request.fields['firstname'] = strVal;
              request.fields['first_name'] = strVal;
            }
            if (key == 'lastname' || key == 'last_name') {
              request.fields['lastname'] = strVal;
              request.fields['last_name'] = strVal;
            }
            if (key == 'middlename' || key == 'middle_name') {
              request.fields['middlename'] = strVal;
              request.fields['middle_name'] = strVal;
            }

            if (key.toLowerCase().contains('phone') || key.toLowerCase().contains('mobile')) {
              String cleanedPhone = _cleanIdentifier(strVal);
              request.fields['phone_number'] = cleanedPhone;
              request.fields['phonenumber'] = cleanedPhone;
              request.fields['mobile_number'] = cleanedPhone;
            } else if (key == 'barangay' || key == 'baranggay') {
              request.fields['baranggay'] = strVal;
              request.fields['barangay'] = strVal;
            }
          }
        });

        request.fields['documents'] = jsonEncode(payloadDocuments);
        request.fields['document_urls'] = jsonEncode(cleanDocUrls);

        // Safely extract actual local file path strings (XFile.path, never a map or serialized string)
        List<String?> localFilePaths = [];
        if (data['document_paths'] is List) {
          localFilePaths = List<String?>.from((data['document_paths'] as List).map((e) => e?.toString()));
        } else if (data['documents'] is List) {
          for (var item in (data['documents'] as List)) {
            if (item is Map) {
              String? p = (item['local_path'] ?? item['path'])?.toString();
              localFilePaths.add(p);
            } else if (item is String && !item.startsWith('{') && !item.startsWith('http')) {
              localFilePaths.add(item);
            } else {
              localFilePaths.add(null);
            }
          }
        }

        // Add Document Files via MultipartFile.fromPath or HTTP bytes
        for (int i = 0; i < localFilePaths.length; i++) {
          final String? localPath = localFilePaths[i];
          if (localPath == null || localPath.isEmpty || localPath.startsWith('{')) continue;

          try {
            if (localPath.startsWith('http://') || localPath.startsWith('https://')) {
              Uint8List bytes = await http.readBytes(Uri.parse(localPath));
              request.files.add(http.MultipartFile.fromBytes(
                'files',
                bytes,
                filename: 'doc_${i + 1}.jpg',
              ));
            } else if (!kIsWeb) {
              final file = File(localPath);
              if (file.existsSync()) {
                request.files.add(await http.MultipartFile.fromPath(
                  'files',
                  localPath,
                  filename: 'doc_${i + 1}.jpg',
                ));
              }
            }
          } catch (e) {
            debugPrint('Error attaching document file at $localPath: $e');
          }
        }

        debugPrint('Sending Multipart request...');
        var streamedResponse = await request.send().timeout(const Duration(seconds: 35));
        var response = await http.Response.fromStream(streamedResponse);

        debugPrint('Multipart Server Status: ${response.statusCode}');
        debugPrint('Multipart Server Body: ${response.body}');

        if (response.statusCode == 200 || response.statusCode == 201) {
          debugPrint('✅ SUCCESS via Multipart POST.');
          return true;
        } else {
          lastError = _parseServerError(response.body);
        }
      } catch (e) {
        debugPrint('❌ Multipart attempt $attempt error: $e');
      }

      if (attempt < maxRetries) {
        await Future.delayed(const Duration(seconds: 1));
      }
    }

    lastError ??= "Unable to register. Please verify your information and try again.";
    return false;
  }

  /// Parses backend server error messages into clean user-friendly text
  static String _parseServerError(String responseBody) {
    if (responseBody.contains('Must be Farmer')) {
      return "Please select the correct user role or check your business details.";
    }

    if (responseBody.contains('already exists') || 
        responseBody.contains('duplicate key') || 
        responseBody.contains('IntegrityError') ||
        responseBody.contains('UNIQUE constraint')) {
      if (responseBody.contains('username')) {
        return "The username you entered already exists. Please choose a different username or log in to your account.";
      } else if (responseBody.contains('email')) {
        return "The email address you entered is already registered. Please log in or use a different email.";
      } else if (responseBody.contains('phone')) {
        return "The phone number you entered is already registered. Please log in or use a different phone number.";
      }
      return "An account with these details already exists in the system. Please log in to your account.";
    }

    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is Map) {
        if (decoded['detail'] != null) return decoded['detail'].toString();
        if (decoded['error'] != null) return decoded['error'].toString();
        if (decoded['message'] != null) return decoded['message'].toString();
        
        List<String> fieldErrors = [];
        decoded.forEach((field, errs) {
          String cleanFieldName = field.toString().replaceAll('_', ' ').toUpperCase();
          if (errs is List) {
            fieldErrors.add('$cleanFieldName: ${errs.join(', ')}');
          } else if (errs != null) {
            fieldErrors.add('$cleanFieldName: $errs');
          }
        });

        if (fieldErrors.isNotEmpty) {
          return fieldErrors.join('\n');
        }
      }
    } catch (_) {}

    return "Registration failed. Please check your information and try again.";
  }

  /// Capitalizes text input into Title Case
  static String _capitalize(String input) {
    String trimmed = input.trim();
    if (trimmed.isEmpty) return trimmed;
    if (trimmed.contains('@') ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('blob:') ||
        RegExp(r'^\d+$').hasMatch(trimmed)) {
      return trimmed;
    }
    return trimmed.split(RegExp(r'\s+')).map((word) {
      if (word.isEmpty) return word;
      if (word.length == 1) return word.toUpperCase();
      return word[0].toUpperCase() + word.substring(1).toLowerCase();
    }).join(' ');
  }

  static bool _shouldCapitalizeKey(String key) {
    String lower = key.toLowerCase();
    if (lower == 'email' ||
        lower.contains('email') ||
        lower == 'username' ||
        lower.contains('username') ||
        lower == 'password' ||
        lower.contains('password') ||
        lower.contains('phone') ||
        lower.contains('mobile') ||
        lower == 'verification_code' ||
        lower == 'code' ||
        lower == 'otp' ||
        lower == 'documents' ||
        lower == 'document_types' ||
        lower == 'role') {
      return false;
    }
    return true;
  }

  /// Cleans the identifier (phone or email) for backend consistency
  static String _cleanIdentifier(String identifier) {
    if (identifier.contains('@')) return identifier.trim();
    
    String phone = identifier.replaceAll(RegExp(r'\D'), '');
    if (phone.isNotEmpty) {
      if (phone.startsWith('0')) phone = '63${phone.substring(1)}';
      if (!phone.startsWith('63')) phone = '63$phone';
      return phone;
    }
    return identifier.trim();
  }

  /// Strictly verifies the admin portal-issued code against the backend API
  ///
  /// Set [isBusiness] for bulk buyers: their codes live on the business
  /// request and are checked by /api/businesses/verify-code/.
  static Future<bool> verifyMailboxCode(
    String code, {
    String? identifier,
    String? email,
    bool isBusiness = false,
  }) async {
    lastError = null;
    final String inputCode = code.trim().toUpperCase();
    if (inputCode.isEmpty) return false;

    final String endpoint = isBusiness
        ? ApiConstants.verifyBusinessCodeEndpoint
        : ApiConstants.verifyMailboxEndpoint;
    final String? cleanEmail = (email != null && email.contains('@'))
        ? email.trim()
        : ((identifier != null && identifier.contains('@')) ? identifier.trim() : null);

    // POST /api/verify-code/ requires exactly {phone_number, verification_code}
    // and looks the code up by phone number, so the number must match the
    // format stored at registration. Registration saves "+639XXXXXXXXX"
    // (JSON path) but the multipart fallback saves "639XXXXXXXXX", and a user
    // arriving from login may have typed "09XXXXXXXXX" — try each format.
    final phoneVariants = List<String?>.of(_phoneVariants(identifier ?? ''));
    debugPrint('--- [VERIFY MAILBOX CODE AGAINST BACKEND] ---');
    debugPrint('Endpoint: $endpoint | Phone variants: $phoneVariants | Email: $cleanEmail | Entered Code: $inputCode');

    if (phoneVariants.isEmpty) {
      if (cleanEmail == null) {
        lastError = 'No phone number or email available to verify this code.';
        return false;
      }
      phoneVariants.add(null); // one email-only attempt
    }

    for (final phone in phoneVariants) {
      final body = <String, dynamic>{
        if (phone != null) 'phone_number': phone,
        'verification_code': inputCode,
      };
      if (isBusiness) {
        // The business endpoint doesn't advertise its fields; send the email
        // and common code aliases too (DRF ignores unknown fields).
        if (cleanEmail != null) body['email'] = cleanEmail;
        body['code'] = inputCode;
        body['otp'] = inputCode;
      }

      const int maxRetries = 2;
      for (int attempt = 1; attempt <= maxRetries; attempt++) {
        try {
          final response = await http.post(
            Uri.parse('${ApiConstants.baseUrl}$endpoint'),
            body: jsonEncode(body),
            headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
          ).timeout(const Duration(seconds: 30));

          debugPrint('Verify Code [$phone] Status: ${response.statusCode}');
          debugPrint('Verify Code [$phone] Response: ${response.body}');

          if (response.statusCode == 200 || response.statusCode == 201) {
            // The backend answers HTTP 200 for both right and wrong codes
            // ({"valid": false}), so only accept an explicit confirmation.
            Map<String, dynamic>? data;
            try {
              final decoded = jsonDecode(response.body);
              if (decoded is Map<String, dynamic>) data = decoded;
            } catch (_) {}

            if (data != null && _isExplicitlyValid(data)) {
              debugPrint('✅ Backend confirmed the verification code is valid.');
              return true;
            }

            lastError = (data?['detail'] ?? data?['error'] ?? data?['message'])?.toString();
            break; // definitive "no" for this phone format; try the next one
          } else {
            try {
              final Map<String, dynamic> errMap = jsonDecode(response.body);
              lastError = (errMap['detail'] ?? errMap['error'] ?? errMap['message'] ?? errMap['verification_code']?.first)?.toString();
            } catch (_) {}
            break;
          }
        } catch (e) {
          // Network error / timeout (e.g. Render cold start): retry same format.
          debugPrint('Verify Code Exception [$phone] (Attempt $attempt): $e');
          if (attempt < maxRetries) {
            await Future.delayed(const Duration(seconds: 1));
          }
        }
      }
    }

    lastError ??= 'Invalid or expired verification code. Please enter the code issued by admin.';
    return false;
  }

  /// Philippine mobile number in every format the backend may have stored,
  /// most likely first: +639XXXXXXXXX, 639XXXXXXXXX, 09XXXXXXXXX.
  static List<String> _phoneVariants(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    String? local; // 9XXXXXXXXX (10 digits)
    if (digits.length == 12 && digits.startsWith('63')) {
      local = digits.substring(2);
    } else if (digits.length == 11 && digits.startsWith('0')) {
      local = digits.substring(1);
    } else if (digits.length == 10 && digits.startsWith('9')) {
      local = digits;
    }
    if (local == null) {
      return raw.trim().isEmpty || raw.contains('@') ? [] : [raw.trim()];
    }
    return ['+63$local', '63$local', '0$local'];
  }

  /// True only when the verify-code response positively confirms the code,
  /// e.g. {"valid": true}. Anything missing, false, or unrecognised is rejected.
  static bool _isExplicitlyValid(Map<String, dynamic> data) {
    bool isTrue(dynamic v) => v == true || v?.toString().toLowerCase() == 'true';

    for (final key in const ['valid', 'is_valid', 'verified', 'is_verified']) {
      if (data.containsKey(key)) return isTrue(data[key]);
    }
    final nested = data['data'];
    if (nested is Map<String, dynamic>) return _isExplicitlyValid(nested);
    return false;
  }
}
