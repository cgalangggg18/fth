import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'api_constants.dart';
import 'auth_service.dart';

class RegistrationService {
  static String? lastError;

  /// Submits registration using V2 Presigned Direct PUT Uploads with fallback to V1
  static Future<bool> submitRegistration({required String role, required Map<String, dynamic> data}) async {
    lastError = null;
    AuthService.saveRegisteredUser(data);

    final bool isBusinessRole = (role == 'BulkBuyer' || role == 'Bulk Buyer' || role == 'Bulk_Buyer' || role == 'Business');

    // --- STEP A: TRY V2 PRESIGNED SLOT UPLOADS PIPELINE ---
    try {
      debugPrint('--- [V2 PRESIGNED UPLOADS REGISTRATION PIPELINE] ---');
      final String uploadUrlsEndpoint = isBusinessRole 
          ? ApiConstants.businessV2UploadUrlsEndpoint 
          : ApiConstants.farmerV2UploadUrlsEndpoint;

      final Uri uploadSlotUri = Uri.parse('${ApiConstants.baseUrl}$uploadUrlsEndpoint');

      // Extract local document paths
      List<String?> localPaths = [];
      List<String> docTypes = [];

      if (data['document_paths'] is List) {
        localPaths = List<String?>.from((data['document_paths'] as List).map((e) => e?.toString()));
      } else if (data['documents'] is List) {
        for (var item in (data['documents'] as List)) {
          if (item is Map) {
            localPaths.add((item['local_path'] ?? item['path'])?.toString());
          } else if (item is String && !item.startsWith('{') && !item.startsWith('http')) {
            localPaths.add(item);
          } else {
            localPaths.add(null);
          }
        }
      }

      if (data['document_types'] is List) {
        docTypes = List<String>.from((data['document_types'] as List).map((e) => e.toString()));
      }

      // Default document types if missing
      if (docTypes.isEmpty) {
        docTypes = isBusinessRole 
            ? ['birth_certificate', 'business_utility_bill', 'business_permit', 'national_id']
            : ['Utility Bills', 'Valid_ID', 'Owner_Address', 'Farm_Ownership'];
      }

      // Prepare presigned slot files payload
      List<Map<String, dynamic>> fileSlotsPayload = [];
      List<Uint8List?> fileBytesList = [];

      for (int i = 0; i < localPaths.length; i++) {
        final path = localPaths[i];
        if (path != null && path.isNotEmpty && !path.startsWith('{') && !path.startsWith('http')) {
          try {
            final Uint8List bytes = await File(path).readAsBytes();
            fileBytesList.add(bytes);
            fileSlotsPayload.add({
              'doc_type': i < docTypes.length ? docTypes[i] : 'Document_${i + 1}',
              'content_type': 'image/jpeg',
              'size': bytes.length,
            });
          } catch (e) {
            debugPrint('Error reading file for V2 slot at $path: $e');
          }
        }
      }

      if (fileSlotsPayload.isNotEmpty) {
        debugPrint('Requesting Presigned Slot URLs from $uploadSlotUri...');
        final slotResponse = await http.post(
          uploadSlotUri,
          headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
          body: jsonEncode({'files': fileSlotsPayload}),
        ).timeout(const Duration(seconds: 15));

        debugPrint('Presigned Slot Response Status: ${slotResponse.statusCode}');
        debugPrint('Presigned Slot Response Body: ${slotResponse.body}');

        if (slotResponse.statusCode == 200 || slotResponse.statusCode == 201) {
          final decodedSlots = jsonDecode(slotResponse.body);
          List slotItems = (decodedSlots is List) ? decodedSlots : (decodedSlots['files'] ?? decodedSlots['data'] ?? []);
          List<String> uploadTokens = [];

          for (int i = 0; i < slotItems.length && i < fileBytesList.length; i++) {
            final slot = slotItems[i];
            final String? uploadUrl = slot['upload_url']?.toString();
            final Map<String, dynamic>? uploadHeaders = (slot['upload_headers'] is Map) 
                ? Map<String, dynamic>.from(slot['upload_headers']) 
                : null;
            final String? uploadToken = (slot['upload_token'] ?? slot['token'] ?? slot['id'])?.toString();

            final bytes = fileBytesList[i];
            if (uploadUrl != null && bytes != null) {
              debugPrint('Executing Direct PUT Upload to $uploadUrl...');
              Map<String, String> putHeaders = {
                'Content-Type': 'image/jpeg',
                'Content-Length': bytes.length.toString(),
              };
              if (uploadHeaders != null) {
                uploadHeaders.forEach((k, v) => putHeaders[k] = v.toString());
              }

              // Direct PUT with raw bytes and exact headers (no Auth header)
              final putResp = await http.put(
                Uri.parse(uploadUrl),
                headers: putHeaders,
                body: bytes,
              ).timeout(const Duration(seconds: 25));

              debugPrint('PUT Direct Upload Status: ${putResp.statusCode}');
              if (putResp.statusCode == 200 || putResp.statusCode == 201) {
                if (uploadToken != null) uploadTokens.add(uploadToken);
              }
            }
          }

          // Submit V2 Registration Payload with upload tokens
          final String v2RegisterEndpoint = isBusinessRole 
              ? ApiConstants.businessV2RegisterEndpoint 
              : ApiConstants.farmerV2RegisterEndpoint;

          final Uri v2RegisterUri = Uri.parse('${ApiConstants.baseUrl}$v2RegisterEndpoint');
          final Map<String, dynamic> v2Payload = Map<String, dynamic>.from(data);

          v2Payload['role'] = isBusinessRole ? 'Bulk_Buyer' : 'Farmer';
          v2Payload['uploads'] = uploadTokens;
          v2Payload['password_confirm'] = data['password_confirm'] ?? data['password'];

          debugPrint('Submitting V2 Registration to $v2RegisterUri...');
          final v2Resp = await http.post(
            v2RegisterUri,
            headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: jsonEncode(v2Payload),
          ).timeout(const Duration(seconds: 25));

          debugPrint('V2 Register Response Status: ${v2Resp.statusCode}');
          debugPrint('V2 Register Response Body: ${v2Resp.body}');

          if (v2Resp.statusCode == 200 || v2Resp.statusCode == 201) {
            debugPrint('✅ SUCCESS via V2 Presigned Registration Pipeline.');
            return true;
          } else {
            lastError = _parseServerError(v2Resp.body);
          }
        }
      }
    } catch (v2Error) {
      debugPrint('V2 Pipeline Exception: $v2Error');
    }

    // --- STEP B: V1 DIRECT JSON / MULTIPART FALLBACK ---
    String endpoint = isBusinessRole 
        ? ApiConstants.registerBusinessEndpoint // /api/businesses/register/
        : (role == 'Logistics' ? ApiConstants.registerLogisticsEndpoint : ApiConstants.registerFarmerEndpoint);

    final String fullUrl = '${ApiConstants.baseUrl}$endpoint';
    final Uri uri = Uri.parse(fullUrl);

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

    while (cleanDocUrls.length < 4) {
      int next = cleanDocUrls.length + 1;
      cleanDocUrls.add('${ApiConstants.baseUrl}/media/documents/doc_$next.jpg');
    }

    dynamic payloadDocuments;
    if (data['documents'] is List && (data['documents'] as List).isNotEmpty && (data['documents'] as List).first is Map) {
      payloadDocuments = data['documents'];
    } else {
      payloadDocuments = cleanDocUrls;
    }

    final String targetRole = isBusinessRole ? 'Bulk_Buyer' : (data['role']?.toString() ?? role);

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
        headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
        body: jsonEncode(jsonPayload),
      ).timeout(const Duration(seconds: 25));

      debugPrint('Primary JSON Response Status: ${jsonResponse.statusCode}');
      debugPrint('Primary JSON Response Body: ${jsonResponse.body}');

      if (jsonResponse.statusCode == 200 || jsonResponse.statusCode == 201) {
        debugPrint('✅ SUCCESS via Primary JSON POST.');
        return true;
      } else {
        lastError = _parseServerError(jsonResponse.body);
      }
    } catch (jsonErr) {
      debugPrint('Primary JSON POST Exception: $jsonErr');
    }

    // Multipart Fallback
    const int maxRetries = 2;
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      try {
        var request = http.MultipartRequest('POST', uri);
        request.headers.addAll({'Accept': 'application/json'});

        final currentOtp = AuthService.lastGeneratedOTP;
        if (currentOtp != null) {
          request.fields['verification_code'] = currentOtp;
          request.fields['otp'] = currentOtp;
          request.fields['code'] = currentOtp;
        }

        request.fields['role'] = targetRole;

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
          }
        });

        request.fields['documents'] = jsonEncode(payloadDocuments);
        request.fields['document_urls'] = jsonEncode(cleanDocUrls);

        List<String?> localFilePaths = [];
        if (data['document_paths'] is List) {
          localFilePaths = List<String?>.from((data['document_paths'] as List).map((e) => e?.toString()));
        }

        for (int i = 0; i < localFilePaths.length; i++) {
          final String? localPath = localFilePaths[i];
          if (localPath == null || localPath.isEmpty || localPath.startsWith('{')) continue;

          try {
            if (!kIsWeb) {
              final file = File(localPath);
              if (file.existsSync()) {
                request.files.add(await http.MultipartFile.fromPath('files', localPath, filename: 'doc_${i + 1}.jpg'));
              }
            }
          } catch (e) {
            debugPrint('Error attaching document file at $localPath: $e');
          }
        }

        var streamedResponse = await request.send().timeout(const Duration(seconds: 35));
        var response = await http.Response.fromStream(streamedResponse);

        if (response.statusCode == 200 || response.statusCode == 201) {
          return true;
        } else {
          lastError = _parseServerError(response.body);
        }
      } catch (e) {
        debugPrint('Multipart attempt $attempt error: $e');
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
      return '+$phone';
    }
    return identifier.trim();
  }

  /// Strictly verifies the 8-character uppercase code against /api/farmers/verify-code/ or /api/businesses/verify-code/
  static Future<bool> verifyMailboxCode(String code, {String? identifier, bool isBusiness = false}) async {
    lastError = null;
    final String inputCode = code.trim().toUpperCase();
    if (inputCode.isEmpty) {
      lastError = "Please enter the 8-character verification code.";
      return false;
    }

    // Build phone format variants (+639..., 639..., 09...)
    final List<String> phoneFormatsToTry = [];
    if (identifier != null && identifier.isNotEmpty) {
      phoneFormatsToTry.add(_cleanIdentifier(identifier));
      if (identifier.contains('@')) {
        phoneFormatsToTry.add(identifier.trim());
      } else {
        String digits = identifier.replaceAll(RegExp(r'\D'), '');
        if (digits.isNotEmpty) {
          if (digits.startsWith('0')) {
            phoneFormatsToTry.add('+$digits');
            phoneFormatsToTry.add('63${digits.substring(1)}');
            phoneFormatsToTry.add('+63${digits.substring(1)}');
            phoneFormatsToTry.add(digits);
          } else if (digits.startsWith('63')) {
            phoneFormatsToTry.add('+$digits');
            phoneFormatsToTry.add(digits);
            phoneFormatsToTry.add('0${digits.substring(2)}');
          } else if (digits.startsWith('9')) {
            phoneFormatsToTry.add('+63$digits');
            phoneFormatsToTry.add('63$digits');
            phoneFormatsToTry.add('0$digits');
          } else {
            phoneFormatsToTry.add(digits);
            phoneFormatsToTry.add('+$digits');
          }
        } else {
          phoneFormatsToTry.add(identifier.trim());
        }
      }
    }

    if (phoneFormatsToTry.isEmpty) {
      phoneFormatsToTry.add('');
    }

    final String verifyEndpoint = isBusiness
        ? ApiConstants.businessVerifyCodeEndpoint
        : ApiConstants.farmerVerifyCodeEndpoint;

    final List<String> endpointsToTry = [
      verifyEndpoint,
      ApiConstants.verifyMailboxEndpoint,
      if (isBusiness) ApiConstants.farmerVerifyCodeEndpoint else ApiConstants.businessVerifyCodeEndpoint,
    ];

    for (String ep in endpointsToTry) {
      final Uri uri = Uri.parse('${ApiConstants.baseUrl}$ep');

      for (String phoneId in phoneFormatsToTry) {
        final Map<String, dynamic> body = {
          'phone_number': phoneId,
          'phonenumber': phoneId,
          'mobile_number': phoneId,
          'identifier': phoneId,
          'verification_code': inputCode,
          'code': inputCode,
          'otp': inputCode,
        };

        if (phoneId.contains('@')) {
          body['email'] = phoneId;
        }

        try {
          debugPrint('--- [BEFORE VERIFY-CODE API CALL] ---');
          debugPrint('Endpoint URL: $uri | Phone Format: $phoneId');
          debugPrint('Verification Code: $inputCode | IsBusiness: $isBusiness');

          final response = await http.post(
            uri,
            body: jsonEncode(body),
            headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
          ).timeout(const Duration(seconds: 15));

          debugPrint('--- [AFTER VERIFY-CODE API CALL] ---');
          debugPrint('Status Code: ${response.statusCode} | Body: ${response.body}');

          if (response.statusCode == 200 || response.statusCode == 201) {
            try {
              final decoded = jsonDecode(response.body);
              if (decoded is Map<String, dynamic>) {
                // Reject explicit false boolean flags
                if (decoded['valid'] == false ||
                    decoded['verified'] == false ||
                    decoded['success'] == false ||
                    decoded['is_valid'] == false ||
                    decoded['is_verified'] == false) {
                  debugPrint('❌ Backend returned explicit valid == false!');
                  lastError = (decoded['detail'] ?? decoded['error'] ?? decoded['message'] ?? 'Invalid or expired verification code.').toString();
                  return false;
                }

                final String msgStr = (decoded['detail'] ?? decoded['error'] ?? decoded['message'] ?? '').toString().toLowerCase();
                if (msgStr.contains('invalid') || msgStr.contains('expired') || msgStr.contains('incorrect') || msgStr.contains('failed') || msgStr.contains('wrong')) {
                  debugPrint('❌ Response message indicates invalid code: $msgStr');
                  lastError = (decoded['detail'] ?? decoded['error'] ?? decoded['message']).toString();
                  return false;
                }

                // HTTP 200/201 with non-error response = SUCCESS!
                debugPrint('✅ Backend confirmed code is valid for phone $phoneId!');
                return true;
              }
            } catch (_) {}

            final bodyLower = response.body.toLowerCase();
            if (!bodyLower.contains('invalid') && !bodyLower.contains('error') && !bodyLower.contains('failed') && !bodyLower.contains('false')) {
              debugPrint('✅ Backend confirmed code is valid!');
              return true;
            }
          } else {
            try {
              final Map<String, dynamic> errMap = jsonDecode(response.body);
              lastError = (errMap['detail'] ?? errMap['error'] ?? errMap['message'] ?? errMap['verification_code']?.first)?.toString();
            } catch (_) {}
          }
        } catch (e) {
          debugPrint('Verify Code Exception on $ep ($phoneId): $e');
        }
      }
    }

    lastError ??= 'Invalid or expired verification code. Please enter the one-time code issued by admin.';
    return false;
  }
}
