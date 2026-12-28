import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_constants.dart';
import 'registration_service.dart';

/// Finds out early in a sign-up whether a mobile number already has an
/// account, so nobody fills in every step and uploads documents for nothing.
///
/// The server has no "check this number" API yet. Until it has one, this
/// sends ONLY the number to the role's older (V1) register API. That API
/// checks the number, and can never make an account from it because every
/// other detail is missing. The app itself registers through V2, which has
/// its own limit, so checks never use up a real registration try.
///
/// When the backend adds a check API, only [_ask] has to change.
class PhoneCheck {
  PhoneCheck._();

  /// Shown under the number.
  static const String takenMessage = 'This number is already used by another account.';

  /// Changes when a used number is found, so the notice under the box shows.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static final Set<String> _used = {};
  static final Set<String> _free = {};

  /// +639XXXXXXXXX, or null when [phone] is not a PH mobile number.
  static String? _key(String? phone) {
    final variants = RegistrationService.phMobileVariants(phone);
    return variants.isEmpty ? null : variants.first;
  }

  /// True when the server already said [phone] has an account.
  static bool isKnownUsed(String? phone) => _used.contains(_key(phone));

  /// Remembers that the server refused [phone] as already used.
  static void markUsed(String? phone) {
    final key = _key(phone);
    if (key == null) return;
    _free.remove(key);
    _used.add(key);
    revision.value++;
  }

  /// True: another account has the number. False: it is free. Null: the
  /// check could not be done (no internet, server busy or asleep). The
  /// sign-up then goes on, and the server still checks when it is submitted.
  static Future<bool?> isUsed(String role, String phone, {http.Client? client}) async {
    final key = _key(phone);
    if (key == null) return null;
    if (_used.contains(key)) {
      revision.value++;
      return true;
    }
    if (_free.contains(key)) return false;
    final used = await _ask(role, key, client);
    if (used == true) markUsed(key);
    if (used == false) _free.add(key);
    return used;
  }

  static Future<bool?> _ask(String role, String phone, http.Client? client) async {
    final (path, field) = switch (role) {
      'Farmer' => (ApiConstants.farmerV1RegisterEndpoint, 'phonenumber'),
      'Bulk_Buyer' => (ApiConstants.businessV1RegisterEndpoint, 'phone_number'),
      _ => (ApiConstants.moverV1RegisterEndpoint, 'phone_number'),
    };
    final post = client?.post ?? http.post;
    try {
      final response = await post(
        Uri.parse('${ApiConstants.baseUrl}$path'),
        headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
        body: jsonEncode({field: phone}),
      ).timeout(const Duration(seconds: 15));
      return readAnswer(response.statusCode, response.body, field);
    } catch (e) {
      debugPrint('PhoneCheck: not checked (${e.runtimeType})');
      return null;
    }
  }

  /// Reads the server's list of problems: only the ones about the number count.
  @visibleForTesting
  static bool? readAnswer(int status, String body, String field) {
    if (status != 400) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final problem = decoded[field];
      if (problem == null) return false;
      return RegistrationService.isPhoneTaken('phone $problem') ? true : null;
    } on FormatException {
      return null;
    }
  }

  @visibleForTesting
  static void reset() {
    _used.clear();
    _free.clear();
  }
}
