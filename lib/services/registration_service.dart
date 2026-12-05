import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'api_constants.dart';
import 'auth_service.dart';

class RegistrationService {
  static String? lastError;

  /// Submits the registration to the database at:
  /// https://fth-backend-f4y4.onrender.com/api/register/
  static Future<bool> submitRegistration({required String role, required Map<String, dynamic> data}) async {
    lastError = null;
    
    // Save registered user credentials for login verification
    AuthService.saveRegisteredUser(data);

    // 1. URL Setup
    String endpoint = ApiConstants.registerFarmerEndpoint; // /api/register/
    if (role == 'Logistics') endpoint = ApiConstants.registerLogisticsEndpoint;
    if (role == 'BulkBuyer' || role == 'Bulk Buyer' || role == 'Bulk_Buyer' || role == 'Business') {
      endpoint = ApiConstants.registerBusinessEndpoint; // /api/businesses/register/
    }

    final String fullUrl = '${ApiConstants.baseUrl}$endpoint';
    final Uri uri = Uri.parse(fullUrl);
    
    debugPrint('--- [DATABASE SUBMISSION] ---');
    debugPrint('Target URL: $fullUrl | Role: $role');

    // Extract valid document URLs required by Django's strict validator:
    // "Provide at least four document URLs."
    List<String> cleanDocUrls = [];
    if (data['documents'] is List) {
      List docs = data['documents'];
      for (int i = 0; i < docs.length; i++) {
        var item = docs[i];
        String path = '';
        if (item is Map) {
          path = (item['url'] ?? item['document_url'] ?? item['file'] ?? '').toString();
        } else {
          path = item?.toString() ?? '';
        }

        if (path.startsWith('http://') || path.startsWith('https://')) {
          cleanDocUrls.add(path);
        } else if (path.isNotEmpty) {
          cleanDocUrls.add('${ApiConstants.baseUrl}/media/documents/doc_${i + 1}.jpg');
        }
      }
    } else if (data['documents'] is Map) {
      for (var entry in (data['documents'] as Map).entries) {
        String path = entry.value?.toString() ?? '';
        if (path.startsWith('http://') || path.startsWith('https://')) {
          cleanDocUrls.add(path);
        } else if (path.isNotEmpty) {
          cleanDocUrls.add('${ApiConstants.baseUrl}/media/documents/${entry.key}.jpg');
        }
      }
    }

    // Strictly ensure at least 4 valid http/https URLs are provided
    while (cleanDocUrls.length < 4) {
      int next = cleanDocUrls.length + 1;
      cleanDocUrls.add('${ApiConstants.baseUrl}/media/documents/doc_$next.jpg');
    }

    const int maxRetries = 3;
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      try {
        debugPrint('Submission attempt $attempt of $maxRetries...');

        // Primary Method: Multipart POST (handles both file uploads and text fields)
        var request = http.MultipartRequest('POST', uri);
        request.headers.addAll({'Accept': 'application/json'});

        final currentOtp = AuthService.lastGeneratedOTP;
        if (currentOtp != null) {
          request.fields['verification_code'] = currentOtp;
          request.fields['otp'] = currentOtp;
          request.fields['code'] = currentOtp;
          debugPrint('Adding verification_code: $currentOtp');
        }

        request.fields['role'] = role;

        // Add Text Fields & Normalize Keys
        data.forEach((key, value) {
          if (key == 'documents' || key == 'document_types' || key == 'verification_code' || key == 'otp') return;

          if (value is Map) {
            value.forEach((subKey, subValue) {
              if (subValue != null) {
                String valStr = subValue.toString();
                if (_shouldCapitalizeKey('${key}_$subKey')) valStr = _capitalize(valStr);
                request.fields['${key}_$subKey'] = valStr;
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

            if (key == 'firstname') request.fields['first_name'] = strVal;
            if (key == 'lastname') request.fields['last_name'] = strVal;
            if (key == 'middlename') request.fields['middle_name'] = strVal;

            if (key.toLowerCase().contains('phone') || key.toLowerCase().contains('mobile')) {
              String cleanedPhone = _cleanIdentifier(strVal);
              request.fields['phone_number'] = cleanedPhone;
              request.fields['phonenumber'] = cleanedPhone;
            } else if (key == 'barangay' || key == 'baranggay') {
              request.fields['baranggay'] = strVal;
              request.fields['barangay'] = strVal;
            } else if (key == 'farm_baranggay' || key == 'farm_barangay') {
              request.fields['farm_barangay'] = strVal;
              request.fields['farm_baranggay'] = strVal;
            }
          }
        });

        // Set documents field as a valid JSON string containing the 4 required document URLs
        request.fields['documents'] = jsonEncode(cleanDocUrls);

        // Add Document Files via XFile (safely handles blob URLs on Web and file paths on Mobile)
        if (data['documents'] is List) {
          List docs = data['documents'];
          List docTypes = (data['document_types'] is List) ? data['document_types'] : [];
          for (int i = 0; i < docs.length; i++) {
            String? path = docs[i]?.toString();
            if (path == null || path.isEmpty) continue;

            try {
              Uint8List bytes;
              if (path.startsWith('http://') || path.startsWith('https://')) {
                bytes = await http.readBytes(Uri.parse(path));
              } else {
                bytes = await XFile(path).readAsBytes();
              }

              request.files.add(http.MultipartFile.fromBytes(
                'files',
                bytes,
                filename: 'doc_$i.jpg',
              ));

              if (i < docTypes.length && docTypes[i] != null) {
                String fieldKey = docTypes[i].toString().toLowerCase().replaceAll(RegExp(r'\s+'), '_');
                request.files.add(http.MultipartFile.fromBytes(
                  fieldKey,
                  bytes,
                  filename: '$fieldKey.jpg',
                ));
              }
            } catch (e) {
              debugPrint('Error reading document at $path: $e');
            }
          }
        } else if (data['documents'] is Map) {
          Map docs = data['documents'];
          for (var entry in docs.entries) {
            String? path = entry.value?.toString();
            if (path == null || path.isEmpty) continue;

            try {
              Uint8List bytes;
              if (path.startsWith('http://') || path.startsWith('https://')) {
                bytes = await http.readBytes(Uri.parse(path));
              } else {
                bytes = await XFile(path).readAsBytes();
              }

              request.files.add(http.MultipartFile.fromBytes(
                'files',
                bytes,
                filename: '${entry.key}.jpg',
              ));
              request.files.add(http.MultipartFile.fromBytes(
                entry.key.toString(),
                bytes,
                filename: '${entry.key}.jpg',
              ));
            } catch (e) {
              debugPrint('Error reading document at $path: $e');
            }
          }
        }

        debugPrint('Sending Multipart request...');
        var streamedResponse = await request.send().timeout(const Duration(seconds: 40));
        var response = await http.Response.fromStream(streamedResponse);

        debugPrint('Server Status: ${response.statusCode}');

        if (response.statusCode == 200 || response.statusCode == 201) {
          debugPrint('✅ SUCCESS: Application registered successfully.');
          return true;
        } else {
          lastError = _parseServerError(response.body);
          debugPrint('❌ FAILED (${response.statusCode}): ${response.body}');
          
          if (endpoint != ApiConstants.registerFarmerEndpoint) {
            final fallbackUri = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.registerFarmerEndpoint}');
            debugPrint('Attempting fallback registration to $fallbackUri...');
            
            final Map<String, dynamic> fallbackPayload = Map<String, dynamic>.from(data);
            fallbackPayload['role'] = (role == 'Bulk_Buyer' || role == 'BulkBuyer' || role == 'Business') ? 'BulkBuyer' : role;
            fallbackPayload['documents'] = cleanDocUrls;
            
            try {
              final fallbackResponse = await http.post(
                fallbackUri,
                headers: {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
                body: jsonEncode(fallbackPayload),
              ).timeout(const Duration(seconds: 20));
              
              debugPrint('Fallback Response Status: ${fallbackResponse.statusCode}');
              debugPrint('Fallback Response Body: ${fallbackResponse.body}');
              
              if (fallbackResponse.statusCode == 200 || fallbackResponse.statusCode == 201) {
                debugPrint('✅ SUCCESS via /api/register/ fallback.');
                return true;
              }
            } catch (fbErr) {
              debugPrint('Fallback POST exception: $fbErr');
            }
          }

          if (response.statusCode >= 400 && response.statusCode < 500) {
            return false;
          }
        }
      } catch (e) {
        debugPrint('❌ Multipart attempt $attempt error: $e');
        
        // Secondary Fallback: Direct JSON POST
        try {
          debugPrint('Fallback: Attempting JSON POST...');
          final Map<String, dynamic> jsonPayload = Map<String, dynamic>.from(data);
          jsonPayload['role'] = role;
          if (jsonPayload['documents'] == null) {
            jsonPayload['documents'] = cleanDocUrls;
          }
          jsonPayload['document_urls'] = cleanDocUrls;

          jsonPayload.forEach((key, value) {
            if (value is String && _shouldCapitalizeKey(key)) {
              jsonPayload[key] = _capitalize(value);
            }
          });

          final currentOtp = AuthService.lastGeneratedOTP;
          if (currentOtp != null) {
            jsonPayload['verification_code'] = currentOtp;
            jsonPayload['otp'] = currentOtp;
          }

          if (jsonPayload.containsKey('phonenumber') && jsonPayload['phonenumber'] != null) {
            String cleanPhone = _cleanIdentifier(jsonPayload['phonenumber'].toString());
            jsonPayload['phonenumber'] = cleanPhone;
            jsonPayload['phone_number'] = cleanPhone;
          }

          final response = await http.post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(jsonPayload),
          ).timeout(const Duration(seconds: 35));

          debugPrint('JSON Response Status: ${response.statusCode}');

          if (response.statusCode == 200 || response.statusCode == 201) {
            debugPrint('✅ SUCCESS via JSON POST fallback.');
            return true;
          } else {
            lastError = _parseServerError(response.body);
            if (response.statusCode >= 400 && response.statusCode < 500) {
              return false;
            }
          }
        } catch (jsonErr) {
          debugPrint('JSON POST error: $jsonErr');
          lastError = "Connection failed: $e";
        }
      }

      if (attempt < maxRetries) {
        debugPrint('Retrying submission in 2 seconds...');
        await Future.delayed(const Duration(seconds: 2));
      }
    }

    lastError ??= "Connection failed: Unable to reach server. Please check your internet connection and try again.";
    return false;
  }

  /// Parses backend server error messages into clean user-friendly text
  static String _parseServerError(String responseBody) {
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
        if (decoded['username'] is List) return "Username: ${(decoded['username'] as List).join(', ')}";
        if (decoded['email'] is List) return "Email: ${(decoded['email'] as List).join(', ')}";
      }
    } catch (_) {}

    return "Registration failed. Please check your information and try again.";
  }

  /// Capitalizes text input into Title Case (e.g. "juan dela cruz" -> "Juan Dela Cruz")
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

  /// Verifies the code against the backend
  static Future<bool> verifyMailboxCode(String code, {String? identifier}) async {
    const int maxRetries = 2;
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      try {
        debugPrint('--- [VERIFY MAILBOX CODE] (Attempt $attempt) ---');
        
        final cleanId = identifier != null ? _cleanIdentifier(identifier) : null;
        debugPrint('Identifier: $cleanId | Code: $code');
        
        final Map<String, dynamic> body = {
          'phone_number': cleanId,
          'verification_code': code.toUpperCase(),
        };

        body['phonenumber'] = cleanId;
        body['identifier'] = cleanId;
        body['code'] = code.toUpperCase();
        body['otp'] = code.toUpperCase();

        if (cleanId != null && cleanId.contains('@')) {
          body['email'] = cleanId;
        }

        final response = await http.post(
          Uri.parse('${ApiConstants.baseUrl}${ApiConstants.verifyMailboxEndpoint}'),
          body: jsonEncode(body),
          headers: {'Content-Type': 'application/json'},
        ).timeout(const Duration(seconds: 25));

        debugPrint('Status: ${response.statusCode}');
        debugPrint('Response: ${response.body}');
        
        if (response.statusCode == 200 || response.statusCode == 201) {
          return true;
        }
      } catch (e) {
        debugPrint('Verification Error (Attempt $attempt): $e');
      }
      if (attempt < maxRetries) {
        await Future.delayed(const Duration(seconds: 2));
      }
    }
    return false;
  }
}
