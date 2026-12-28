import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'region3_address_service.dart';
import '../models/farmer_registration_model.dart';
import 'api_constants.dart';

class RegistrationService {
  static String? lastError;

  /// True when the last attempt timed out AFTER the register request was
  /// sent, so the server may have created the account anyway.
  static bool lastRegisterTimedOut = false;

  /// The four documents /api/businesses/v2/register/ requires, one each.
  static const List<String> buyerDocumentTypes = [
    'birth_certificate',
    'business_utility_bill',
    'business_permit',
    'national_id',
  ];

  /// The seven documents /api/movers/v2/register/ (and v2/reapply/)
  /// requires, one each.
  static const List<String> moverDocumentTypes = [
    'ltfrb_franchise_for_trucking',
    'vehicle_photo',
    'vehicle_driver_license',
    'national_id',
    'official_receipt',
    'certificate_of_registration',
    'nbi_clearance',
  ];

  /// Farmers, buyers and logistics companies all register through V2
  /// presigned uploads.
  static Future<bool> submitRegistration({required String role, required Map<String, dynamic> data}) async {
    lastError = null;
    lastRegisterTimedOut = false;

    final bool isBusinessRole = (role == 'BulkBuyer' || role == 'Bulk Buyer' || role == 'Bulk_Buyer' || role == 'Business');

    // Every role registers through V2 only. V1 can only send placeholder
    // document links, so falling back to it after a V2 failure created
    // accounts with fake documents. A V2 failure is shown as it is.
    if (isBusinessRole || role == 'Farmer') {
      return _submitViaV2(data: data, kind: isBusinessRole ? _V2Kind.business : _V2Kind.farmer);
    }

    if (role == 'Logistics' || role == 'Mover_Manager') {
      return _submitViaV2(data: data, kind: _V2Kind.mover);
    }

    // Any other role (e.g. a typo such as 'farmer') is refused.
    debugPrint('RegistrationService: unsupported role "$role"');
    lastError = 'This account type cannot be registered from the app.';
    return false;
  }

  /// V2 registration: presigned uploads of every required document, then
  /// Farmer V2 registration needs a map pin for the residence and for the
  /// Farm (`personal_gps_coordinates`, `farm_gps_coordinates`; capstone
  /// ticket 22), each inside its barangay. The app has no map, so it sends
  /// the barangay's pin from the Region III list, as Buyer and Logistics
  /// sign-up do. A pin that can't be found is left out; the server then
  /// says which address needs one.
  static Future<void> _addFarmerPins(Map<String, dynamic> payload) async {
    final homeCode = payload.remove('app_barangay_code')?.toString();
    final farmCode = payload.remove('app_farm_barangay_code')?.toString();
    try {
      final catalogue = await Region3AddressService.load();
      String? pin(String prefix, String? code) {
        // By the barangay's code first (the picker's 9-digit PSGC code,
        // or the 10-digit one the server uses), then by its name.
        final byCode = catalogue.pins[psgc10(code)];
        if (byCode != null) return byCode;
        return catalogue.pinForNames(
          province: '${payload['${prefix}province'] ?? ''}',
          city: '${payload['${prefix}municipality'] ?? payload['${prefix}city'] ?? ''}',
          barangay: '${payload['${prefix}barangay'] ?? payload['${prefix}baranggay'] ?? ''}',
        );
      }

      final home = pin('', homeCode);
      final farm = pin('farm_', farmCode);
      debugPrint('RegistrationService: farmer pins home=${home != null} farm=${farm != null}');
      // No pin in the list: register without one (capstone ticket 48); the
      // Farmer adds it later with "Add map pin".
      if (home != null) {
        payload['personal_gps_coordinates'] = home;
      } else {
        payload['personal_no_pin'] = true;
      }
      if (farm != null) {
        payload['farm_gps_coordinates'] = farm;
      } else {
        payload['farm_no_pin'] = true;
      }
    } catch (e) {
      debugPrint('RegistrationService: Region III pins not loaded: ${e.runtimeType}');
    }
  }

  /// A barangay's PSGC code in the server's 10-digit form: "035402001"
  /// (region 03, province 54, town 02, barangay 001) becomes "0305402001".
  @visibleForTesting
  static String psgc10(String? code) {
    final c = (code ?? '').trim();
    if (c.length == 9 && RegExp(r'^\d{9}$').hasMatch(c)) return '${c.substring(0, 2)}0${c.substring(2)}';
    return c;
  }

  /// POST .../v2/register/ with one upload token per document type.
  static Future<bool> _submitViaV2({required Map<String, dynamic> data, required _V2Kind kind}) async {
    // Set just before the register request goes out: only a timeout after
    // that point can mean the account was created anyway.
    bool registerSent = false;
    try {
      debugPrint('--- [V2 PRESIGNED UPLOADS REGISTRATION PIPELINE] ---');
      final String uploadUrlsEndpoint = switch (kind) {
        _V2Kind.business => ApiConstants.businessV2UploadUrlsEndpoint,
        _V2Kind.mover => ApiConstants.moverV2UploadUrlsEndpoint,
        _V2Kind.farmer => ApiConstants.farmerV2UploadUrlsEndpoint,
      };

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

      final List<String> requiredTypes = switch (kind) {
        _V2Kind.business => buyerDocumentTypes,
        _V2Kind.mover => moverDocumentTypes,
        _V2Kind.farmer => FarmerRegistrationModel.requiredDocumentTypes,
      };

      // Default document types if missing
      if (docTypes.isEmpty) {
        docTypes = List<String>.of(requiredTypes);
      }

      // Pair every local file with its doc_type (document_paths[i] is the file
      // for document_types[i]) and detect its real content type: the backend
      // checks each upload's first bytes against the declared type.
      final List<_PendingUpload> pending = [];
      for (int i = 0; i < localPaths.length; i++) {
        final path = localPaths[i];
        final String docType = i < docTypes.length ? docTypes[i] : 'Document_${i + 1}';
        if (path == null || path.isEmpty || path.startsWith('{') || path.startsWith('http')) {
          debugPrint('[V2] $docType: no local file (path=$path)');
          continue;
        }
        try {
          final Uint8List bytes = await File(path).readAsBytes();
          pending.add(_PendingUpload(docType, path, bytes, _detectContentType(bytes)));
        } catch (e) {
          debugPrint('[V2] $docType: cannot read $path: $e');
        }
      }
      debugPrint('[V2] files ready (${pending.length}): '
          '${pending.map((p) => '${p.docType} [${p.contentType}, ${p.bytes.length} B]').join(' | ')}');

      // Every v2/register/ endpoint accepts exactly one upload for each of
      // its doc_types (5 for farmers, 4 for buyers, 7 for logistics), so stop
      // here with a clear message instead of uploading a partial set.
      final have = pending.map((p) => p.docType).toSet();
      final missing = requiredTypes.where((type) => !have.contains(type)).toList();
      if (missing.isNotEmpty) {
        lastError = 'Missing required document(s): ${missing.join(', ')}. '
            'All ${requiredTypes.length} documents are needed.';
        debugPrint('[V2] ABORT before upload: $lastError');
        return false;
      }

      final tokensByType = await _uploadPending(uploadSlotUri, pending);
      if (tokensByType == null) return false;

      // Submit V2 Registration Payload with one upload token per doc_type.
      final String v2RegisterEndpoint = switch (kind) {
        _V2Kind.business => ApiConstants.businessV2RegisterEndpoint,
        _V2Kind.mover => ApiConstants.moverV2RegisterEndpoint,
        _V2Kind.farmer => ApiConstants.farmerV2RegisterEndpoint,
      };

      final Uri v2RegisterUri = Uri.parse('${ApiConstants.baseUrl}$v2RegisterEndpoint');
      final Map<String, dynamic> v2Payload = Map<String, dynamic>.from(data);

      v2Payload['role'] = switch (kind) {
        _V2Kind.business => 'Bulk_Buyer',
        _V2Kind.mover => 'Mover_Manager',
        _V2Kind.farmer => 'Farmer',
      };
      // Local file details are not part of the request.
      v2Payload
        ..remove('document_paths')
        ..remove('document_types');
      v2Payload['uploads'] = pending.map((p) => tokensByType[p.docType]!).toList();
      v2Payload['password_confirm'] = data['password_confirm'] ?? data['password'];
      if (kind == _V2Kind.farmer) await _addFarmerPins(v2Payload);

      _logV2Payload(v2RegisterUri, v2Payload, tokensByType);
      registerSent = true;
      final v2Resp = await http.post(
        v2RegisterUri,
        headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
        body: jsonEncode(v2Payload),
      ).timeout(const Duration(seconds: 60));

      debugPrint('[V2] register status: ${v2Resp.statusCode}');
      // The body can repeat the new user's details: debug builds only.
      if (kDebugMode && v2Resp.statusCode >= 400) debugPrint('[V2] register body: ${v2Resp.body}');

      if (v2Resp.statusCode == 200 || v2Resp.statusCode == 201) {
        debugPrint('✅ SUCCESS via V2 Presigned Registration Pipeline.');
        return true;
      }
      // The server's own answer (e.g. an address or username problem) is
      // what the user sees.
      lastError = _parseServerError(v2Resp.body, statusCode: v2Resp.statusCode);
      return false;
    } catch (v2Error) {
      debugPrint('V2 Pipeline Exception: $v2Error');
      if (v2Error is TimeoutException && registerSent) {
        // The server may have saved the account before the app gave up.
        lastRegisterTimedOut = true;
        lastError = 'The server took too long to answer, so your registration may already '
            'have gone through. Tap Register again: if it says your username is already '
            'in use, you can continue to verification.';
      } else if (v2Error is TimeoutException) {
        lastError = 'The server is waking up and took too long to answer. '
            'Please wait a moment and try again.';
      } else if (v2Error is FormatException || v2Error is TypeError) {
        lastError = 'The server sent an unexpected answer. Please try again in a minute.';
      } else {
        lastError = 'Could not reach the server. Please check your connection and try again.';
      }
    }
    lastError ??= 'Registration failed. Please try again.';
    return false;
  }

  /// Asks [slotUri] for one presigned upload per file, PUTs each file, and
  /// returns the upload token of each doc_type. Null (with [lastError]) when
  /// any step failed, so nothing half-uploaded is ever registered.
  static Future<Map<String, String>?> _uploadPending(Uri slotUri, List<_PendingUpload> pending) async {
    final slotRequest = pending
        .map((p) => {'doc_type': p.docType, 'content_type': p.contentType, 'size': p.bytes.length})
        .toList();
    debugPrint('[V2] POST $slotUri files=${jsonEncode(slotRequest)}');
    final slotResponse = await http.post(
      slotUri,
      headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
      body: jsonEncode({'files': slotRequest}),
    ).timeout(const Duration(seconds: 60)); // the free Render server can be slow to wake up

    debugPrint('[V2] upload-urls status: ${slotResponse.statusCode}');
    if (slotResponse.statusCode != 200 && slotResponse.statusCode != 201) {
      debugPrint('[V2] upload-urls body: ${slotResponse.body}');
      lastError = _parseServerError(slotResponse.body, statusCode: slotResponse.statusCode);
      return null;
    }
    final decodedSlots = jsonDecode(slotResponse.body);
    // The backend answers {"uploads": [{doc_type, upload_url, upload_headers, upload_token, ...}]}
    final List slotItems = (decodedSlots is List)
        ? decodedSlots
        : (decodedSlots['uploads'] ?? decodedSlots['files'] ?? decodedSlots['data'] ?? []);

    // Match slots to files by doc_type, not by list position.
    final Map<String, Map> slotByType = {};
    for (int i = 0; i < slotItems.length; i++) {
      final slot = slotItems[i];
      if (slot is! Map) continue;
      final type = slot['doc_type']?.toString() ?? (i < pending.length ? pending[i].docType : null);
      if (type != null) slotByType[type] = slot;
    }
    debugPrint('[V2] slots returned for: ${slotByType.keys.toList()}');

    final Map<String, String> tokensByType = {};
    final List<String> failed = [];
    for (final p in pending) {
      final slot = slotByType[p.docType];
      final String? uploadUrl = slot?['upload_url']?.toString();
      final String? uploadToken = (slot?['upload_token'] ?? slot?['token'] ?? slot?['id'])?.toString();
      if (slot == null || uploadUrl == null || uploadToken == null) {
        debugPrint('[V2] ${p.docType}: no upload slot/token in response');
        failed.add('${p.docType} (no upload slot)');
        continue;
      }

      // Direct PUT with raw bytes and the exact signed headers (no Auth header).
      final Map<String, String> putHeaders = {'Content-Type': p.contentType};
      if (slot['upload_headers'] is Map) {
        (slot['upload_headers'] as Map).forEach((k, v) => putHeaders[k.toString()] = v.toString());
      }
      try {
        final putResp = await http
            .put(Uri.parse(uploadUrl), headers: putHeaders, body: p.bytes)
            .timeout(const Duration(seconds: 40));
        debugPrint('[V2] PUT ${p.docType} -> ${putResp.statusCode}');
        if (putResp.statusCode == 200 || putResp.statusCode == 201) {
          tokensByType[p.docType] = uploadToken;
        } else {
          debugPrint('[V2] PUT ${p.docType} body: ${putResp.body}');
          failed.add('${p.docType} (HTTP ${putResp.statusCode})');
        }
      } catch (e) {
        debugPrint('[V2] PUT ${p.docType} exception: $e');
        failed.add('${p.docType} (network error)');
      }
    }

    if (failed.isNotEmpty) {
      lastError = 'Could not upload: ${failed.join(', ')}. '
          'Please check your connection and try again.';
      debugPrint('[V2] ABORT before register: $lastError');
      return null;
    }
    return tokensByType;
  }

  /// Reads the files of [paths] (one per doc_type in [types]) for upload.
  static Future<List<_PendingUpload>> _readPending(List<String?> paths, List<String> types) async {
    final pending = <_PendingUpload>[];
    for (int i = 0; i < paths.length && i < types.length; i++) {
      final path = paths[i];
      if (path == null || path.isEmpty) continue;
      try {
        final Uint8List bytes = await File(path).readAsBytes();
        pending.add(_PendingUpload(types[i], path, bytes, _detectContentType(bytes)));
      } catch (e) {
        debugPrint('[V2] ${types[i]}: cannot read $path: $e');
      }
    }
    return pending;
  }

  /// POST /api/movers/v2/reapply/: a logistics company whose application was
  /// rejected (and whose documents were removed) sends the 7 documents again
  /// with its username and password. [paths] holds one file per
  /// [moverDocumentTypes] entry, in that order.
  static Future<bool> reapplyMover({
    required String username,
    required String password,
    required List<String?> paths,
  }) async {
    lastError = null;
    try {
      final pending = await _readPending(paths, moverDocumentTypes);
      final have = pending.map((p) => p.docType).toSet();
      final missing = moverDocumentTypes.where((t) => !have.contains(t)).toList();
      if (missing.isNotEmpty) {
        lastError = 'All 7 documents are needed. Missing: ${missing.join(', ')}.';
        return false;
      }
      final tokens = await _uploadPending(
        Uri.parse('${ApiConstants.baseUrl}${ApiConstants.moverV2UploadUrlsEndpoint}'),
        pending,
      );
      if (tokens == null) return false;
      final response = await http.post(
        Uri.parse('${ApiConstants.baseUrl}${ApiConstants.moverV2ReapplyEndpoint}'),
        headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
        body: jsonEncode({
          'username': username,
          'password': password,
          'uploads': [for (final p in pending) tokens[p.docType]!],
        }),
      ).timeout(const Duration(seconds: 60));
      if (response.statusCode == 200 || response.statusCode == 201) return true;
      if (response.statusCode == 401) {
        lastError = 'Wrong username or password.';
      } else if (response.statusCode == 409) {
        lastError = 'This account can\'t send new documents: it is already verified, still being reviewed, '
            'or its documents were kept. Contact the FTH team if you were told to reapply.';
      } else {
        lastError = _parseServerError(response.body, statusCode: response.statusCode);
      }
      return false;
    } on TimeoutException {
      lastError = 'The server took too long to answer. Please try again.';
      return false;
    } catch (e) {
      debugPrint('Mover reapply failed: $e');
      lastError = 'Could not reach the server. Please check your connection and try again.';
      return false;
    }
  }

  /// JPEG / PNG / PDF from the file's magic bytes (the backend verifies them).
  static String _detectContentType(Uint8List bytes) {
    if (bytes.length >= 4 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 5 && bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46 && bytes[4] == 0x2D) {
      return 'application/pdf';
    }
    return 'image/jpeg';
  }

  /// Logs what is sent to .../v2/register/: every doc_type with its upload
  /// token, and the payload keys (password fields redacted). Debug builds only.
  static void _logV2Payload(Uri uri, Map<String, dynamic> payload, Map<String, String> tokensByType) {
    if (!kDebugMode) return;
    debugPrint('[V2] POST $uri');
    debugPrint('[V2] uploads (${tokensByType.length}):');
    tokensByType.forEach((type, token) => debugPrint('[V2]   $type -> $token'));
    debugPrint('[V2] document_types: ${payload['document_types']}');
    final redacted = Map<String, dynamic>.from(payload)
      ..updateAll((key, value) => key.toLowerCase().contains('password') ? '***' : value);
    debugPrint('[V2] payload: ${jsonEncode(redacted)}');
  }

  /// True when [message] (a [lastError]) says the username is taken.
  static bool isUsernameTaken(String? message) {
    final m = (message ?? '').toLowerCase();
    return m.contains('username') && (m.contains('already in use') || m.contains('already exists') || m.contains('already taken'));
  }

  /// True when [message] says another account has the mobile number.
  static bool isPhoneTaken(String? message) {
    final m = (message ?? '').toLowerCase();
    return m.contains('phone') && (m.contains('already used') || m.contains('already in use') || m.contains('already registered'));
  }

  /// Parses backend server error messages into clean user-friendly text.
  /// [statusCode] lets a 5xx with no readable body say "try again" instead
  /// of asking the user to check their (correct) details.
  static String _parseServerError(String responseBody, {int? statusCode}) {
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

    if (statusCode != null && statusCode >= 500) {
      return 'The server had a problem. Please try again in a minute.';
    }
    return "Registration failed. Please check your information and try again.";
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
    bool isLogistics = false,
  }) async {
    lastError = null;
    final String inputCode = code.trim().toUpperCase();
    if (inputCode.isEmpty) return false;

    // Logistics codes are checked by /api/movers/verify-code/
    // ({phone_number, verification_code}).
    final String endpoint = isLogistics
        ? ApiConstants.verifyLogisticsCodeEndpoint
        : (isBusiness ? ApiConstants.verifyBusinessCodeEndpoint : ApiConstants.verifyMailboxEndpoint);
    final String? cleanEmail = (email != null && email.contains('@'))
        ? email.trim()
        : ((identifier != null && identifier.contains('@')) ? identifier.trim() : null);

    // POST /api/farmers/verify-code/ requires exactly {phone_number, verification_code}
    // and looks the code up by phone number, so the number must match the
    // format stored at registration. Registration saves "+639XXXXXXXXX"
    // (JSON path) but the multipart fallback saves "639XXXXXXXXX", and a user
    // arriving from login may have typed "09XXXXXXXXX" — try each format.
    final phoneVariants = List<String?>.of(_phoneVariants(identifier ?? ''));
    // The phone number, email and code themselves are never logged.
    debugPrint('--- [VERIFY MAILBOX CODE AGAINST BACKEND] ---');
    debugPrint('Endpoint: $endpoint | Phone formats to try: ${phoneVariants.length} | Code length: ${inputCode.length}');

    if (phoneVariants.isEmpty) {
      if (cleanEmail == null) {
        lastError = 'No phone number or email available to verify this code.';
        return false;
      }
      phoneVariants.add(null); // one email-only attempt
    }

    for (final phone in phoneVariants) {
      final body = <String, dynamic>{
        'phone_number': ?phone,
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

          debugPrint('Verify Code Status: ${response.statusCode}');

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
          debugPrint('Verify Code Exception (Attempt $attempt): ${e.runtimeType}');
          if (attempt < maxRetries) {
            await Future.delayed(const Duration(seconds: 1));
          }
        }
      }
    }

    lastError ??= 'Invalid or expired verification code. Please enter the one-time code issued by admin.';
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

  /// The three ways a Philippine mobile number may be saved on the server
  /// (+639XXXXXXXXX, 639XXXXXXXXX, 09XXXXXXXXX), or an empty list when
  /// [raw] is not a Philippine mobile number (for example a username).
  static List<String> phMobileVariants(String? raw) {
    final variants = _phoneVariants(raw ?? '');
    return variants.length == 3 ? variants : const [];
  }

  /// True when [raw] is a Philippine mobile number such as 09171234567.
  static bool isPhMobileNumber(String? raw) => phMobileVariants(raw).isNotEmpty;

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

/// One local file waiting for a presigned upload slot.
enum _V2Kind { farmer, business, mover }

class _PendingUpload {
  final String docType;
  final String path;
  final Uint8List bytes;
  final String contentType;

  _PendingUpload(this.docType, this.path, this.bytes, this.contentType);
}
