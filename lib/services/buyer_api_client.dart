import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'api_constants.dart';
import 'auth_service.dart';

class AuthExpiredException implements Exception {
  final String message;
  AuthExpiredException([this.message = 'Session expired. Please log in again.']);
  @override
  String toString() => message;
}

class RateLimitException implements Exception {
  final String message;
  RateLimitException([this.message = 'Too many attempts, try again later.']);
  @override
  String toString() => message;
}

class BuyerApiClient {
  static final BuyerApiClient _instance = BuyerApiClient._internal();
  factory BuyerApiClient() => _instance;
  BuyerApiClient._internal();

  static const String _prefAccessKey = 'buyer_access_token';
  static const String _prefRefreshKey = 'buyer_refresh_token';

  String? _accessToken;
  String? _refreshToken;

  // Single-flight Mutex lock for token refresh
  Completer<bool>? _refreshCompleter;

  // Global Auth Failure Callback (navigates to login)
  static VoidCallback? onAuthExpired;

  /// Loads stored tokens from SharedPreferences and AuthService
  Future<void> initTokens() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _accessToken = prefs.getString(_prefAccessKey);
      _refreshToken = prefs.getString(_prefRefreshKey);

      // Fallback from AuthService authenticatedHeaders if present
      if (_accessToken == null || _accessToken!.isEmpty) {
        final authHeader = AuthService.authenticatedHeaders['Authorization'];
        if (authHeader != null && authHeader.startsWith('Bearer ')) {
          _accessToken = authHeader.replaceFirst('Bearer ', '').trim();
        }
      }
    } catch (e) {
      debugPrint('Error initializing BuyerApiClient tokens: $e');
    }
  }

  /// Store BOTH new access and refresh tokens
  Future<void> saveTokens({required String access, String? refresh}) async {
    _accessToken = access;
    if (refresh != null && refresh.isNotEmpty) {
      _refreshToken = refresh;
    }

    AuthService.authenticatedHeaders['Authorization'] = 'Bearer $access';

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefAccessKey, access);
      if (refresh != null && refresh.isNotEmpty) {
        await prefs.setString(_prefRefreshKey, refresh);
      }
    } catch (e) {
      debugPrint('Error saving buyer tokens: $e');
    }
  }

  /// Clears stored tokens on refresh failure / logout
  Future<void> clearTokens() async {
    _accessToken = null;
    _refreshToken = null;
    AuthService.authenticatedHeaders.remove('Authorization');
    AuthService.isAuthenticated = false;
    AuthService.currentUserData = null;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefAccessKey);
      await prefs.remove(_prefRefreshKey);
    } catch (_) {}
  }

  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;

  /// Executes an authenticated HTTP request with automatic token refresh on 401 & Rate Limit detection (429)
  Future<http.Response> request(
    String method,
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    if (_accessToken == null) {
      await initTokens();
    }

    Map<String, String> reqHeaders = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (headers != null) reqHeaders.addAll(headers);

    if (_accessToken != null && _accessToken!.isNotEmpty) {
      reqHeaders['Authorization'] = 'Bearer $_accessToken';
    }

    http.Response response;
    try {
      response = await _executeRaw(method, url, reqHeaders, body, timeout);
    } catch (e) {
      rethrow;
    }

    // Handle 429 Too Many Requests -> No automatic retry
    if (response.statusCode == 429) {
      debugPrint('⛔ 429 Rate Limit hit at $url. No retry attempted.');
      throw RateLimitException('Too many attempts, try again later.');
    }

    // Handle 401 Unauthorized -> Refresh tokens ONCE and retry queued requests
    if (response.statusCode == 401) {
      debugPrint('⚠️ 401 Unauthorized at $url. Attempting Token Refresh...');

      final bool refreshSuccess = await _refreshTokenOnce();
      if (refreshSuccess && _accessToken != null) {
        reqHeaders['Authorization'] = 'Bearer $_accessToken';
        debugPrint('🔄 Retrying original request to $url with refreshed token...');
        response = await _executeRaw(method, url, reqHeaders, body, timeout);

        if (response.statusCode == 429) {
          throw RateLimitException('Too many attempts, try again later.');
        }
      } else {
        await clearTokens();
        onAuthExpired?.call();
        throw AuthExpiredException('Session expired. Please log in again.');
      }
    }

    return response;
  }

  /// Single-flight Token Refresh: Executes POST /api/businesses/token/refresh/ ONCE
  Future<bool> _refreshTokenOnce() async {
    // If a refresh is already running, wait for its result
    if (_refreshCompleter != null) {
      debugPrint('⏳ Waiting for concurrent token refresh to complete...');
      return await _refreshCompleter!.future;
    }

    _refreshCompleter = Completer<bool>();

    try {
      if (_refreshToken == null || _refreshToken!.isEmpty) {
        debugPrint('❌ No refresh token available.');
        _refreshCompleter!.complete(false);
        _refreshCompleter = null;
        return false;
      }

      final refreshUri = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.refreshTokenEndpoint}');
      debugPrint('POST Refresh Token Request to $refreshUri...');

      final response = await http.post(
        refreshUri,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({'refresh': _refreshToken}),
      ).timeout(const Duration(seconds: 15));

      debugPrint('Refresh Response Status: ${response.statusCode}');
      debugPrint('Refresh Response Body: ${response.body}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final newAccess = (decoded['access'] ?? decoded['token'] ?? decoded['key'])?.toString();
          final newRefresh = (decoded['refresh'] ?? _refreshToken)?.toString();

          if (newAccess != null && newAccess.isNotEmpty) {
            await saveTokens(access: newAccess, refresh: newRefresh);
            debugPrint('✅ Tokens refreshed successfully!');
            _refreshCompleter!.complete(true);
            _refreshCompleter = null;
            return true;
          }
        }
      }
    } catch (e) {
      debugPrint('❌ Exception during token refresh: $e');
    }

    _refreshCompleter!.complete(false);
    _refreshCompleter = null;
    return false;
  }

  Future<http.Response> _executeRaw(
    String method,
    Uri url,
    Map<String, String> headers,
    Object? body,
    Duration timeout,
  ) {
    switch (method.toUpperCase()) {
      case 'GET':
        return http.get(url, headers: headers).timeout(timeout);
      case 'POST':
        return http.post(url, headers: headers, body: body).timeout(timeout);
      case 'PUT':
        return http.put(url, headers: headers, body: body).timeout(timeout);
      case 'PATCH':
        return http.patch(url, headers: headers, body: body).timeout(timeout);
      case 'DELETE':
        return http.delete(url, headers: headers, body: body).timeout(timeout);
      default:
        return http.get(url, headers: headers).timeout(timeout);
    }
  }
}
