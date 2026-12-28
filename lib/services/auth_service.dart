import 'dart:async';
import 'map_pins_service.dart';
import 'phone_alerts.dart';
import 'ratings_service.dart';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'api_constants.dart';
import 'api_errors.dart';
import 'offline_cache.dart' show OfflineCache;
import 'delivery_proof.dart';
import 'unsent_messages.dart';
import 'registration_service.dart';

/// Why a login or account request failed. Screens turn this into a message
/// in the user's language; [LoginResult.errorMessage] and
/// [AccountActionResult.message] hold the same thing in English.
enum AuthFailure {
  none,

  /// The username or password box was empty.
  emptyFields,

  /// HTTP 400/401: wrong username or password.
  wrongCredentials,

  /// HTTP 403: the account exists but may not log in here (not verified
  /// yet, or it belongs to another role). See [LoginResult.serverDetail].
  forbidden,

  /// The request timed out: the free server sleeps and needs up to a minute
  /// to start.
  serverStarting,

  /// The phone has no connection to the internet.
  noInternet,

  /// HTTP 5xx or an answer the app could not read.
  serverError,

  /// The server refused what was sent (wrong code, weak password, ...).
  /// The server's own words are in the message.
  rejected,

  /// The mobile number typed is not a Philippine mobile number.
  invalidPhone,

  /// The user left the login screen before the server answered.
  cancelled,
}

class LoginResult {
  final bool success;
  final int statusCode;
  final String errorMessage;
  final Map<String, dynamic>? userData;
  final String? token;

  /// Why the login failed ([AuthFailure.none] on success).
  final AuthFailure failure;

  /// The server's own "detail" text for a refused login, e.g.
  /// "Account verification is required before login." Empty when there is none.
  final String serverDetail;

  /// The server's short name for the refusal (`verification_required`,
  /// `wrong_role_login`, `cannot_log_in_here`). Empty when there is none.
  final String serverCode;

  LoginResult({
    required this.success,
    required this.statusCode,
    required this.errorMessage,
    this.userData,
    this.token,
    this.failure = AuthFailure.none,
    this.serverDetail = '',
    this.serverCode = '',
  });

  /// Farmer login refused because the mailed code was not entered yet.
  bool get needsVerification =>
      serverCode == 'verification_required' || serverDetail.toLowerCase().contains('verification is required');

  /// Farmer login refused because the account is not a farmer account.
  bool get isNotFarmerAccount =>
      serverCode == 'wrong_role_login' || serverDetail.toLowerCase().contains('cannot use farmer login');

  /// Business login refused. The server says this both for an account that
  /// is not verified yet and for an account of another role.
  bool get cannotLogInHere =>
      serverCode == 'cannot_log_in_here' || serverDetail.toLowerCase().contains('cannot log in here');
}

/// Answer of the smaller account requests (new code, recovery, new password).
class AccountActionResult {
  final bool success;
  final AuthFailure failure;

  /// English text for the user: the server's own words when it gave any.
  final String message;

  const AccountActionResult.ok()
      : success = true,
        failure = AuthFailure.none,
        message = '';

  const AccountActionResult.failed(this.failure, this.message) : success = false;
}

class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  /// The free server sleeps when idle and can need up to a minute to wake up.
  static const Duration loginTimeout = Duration(seconds: 60);
  /// How long the opening screen waits for the saved login to be renewed.
  static const Duration startupWait = Duration(seconds: 5);
  static const Duration profileTimeout = Duration(seconds: 30);

  static const Map<String, String> _jsonHeaders = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  static Map<String, String> authenticatedHeaders = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  static bool isAuthenticated = false;
  static Map<String, dynamic>? currentUserData;

  /// True when the current session is a bulk buyer (business) login.
  static bool isBusinessSession = false;

  /// True when the current session is a logistics manager login
  /// (/api/movers/...).
  static bool isLogisticsSession = false;

  /// JWT refresh token from the last login, used to renew the access token
  /// and to log out on the server. Also saved on the device (see
  /// [restoreSession]) so closing the app or browser tab keeps the login.
  static String? _refreshToken;

  /// `/api/farmers`, `/api/businesses` or `/api/movers` for the signed-in role.
  static String get rolePrefix => _rolePrefix;

  static String get _rolePrefix =>
      isLogisticsSession ? '/api/movers' : (isBusinessSession ? '/api/businesses' : '/api/farmers');

  /// Becomes true when the server refuses to renew the session (the user
  /// must log in again). A dashboard can listen to it and show one
  /// "Please log in again" dialog. It goes back to false on login and logout.
  static final ValueNotifier<bool> sessionExpired = ValueNotifier<bool>(false);

  // --------------------------------------------------------------------
  // Waking the server
  // --------------------------------------------------------------------

  static DateTime? _lastWarmUp;

  /// Wakes the sleeping server in the background while the user is still
  /// choosing a language or typing the password. Nothing waits for it and
  /// every error is ignored. It is sent at most once every five minutes.
  static void warmUpServer() {
    final now = DateTime.now();
    final last = _lastWarmUp;
    if (last != null && now.difference(last) < const Duration(minutes: 5)) return;
    _lastWarmUp = now;
    try {
      // No timeout on purpose: nobody waits for this answer.
      unawaited(
        http.get(Uri.parse('${ApiConstants.baseUrl}/')).then<void>((_) {}, onError: (_) {}),
      );
    } catch (_) {
      // Waking the server is only a head start; login works without it.
    }
  }

  // --------------------------------------------------------------------
  // Token renewal
  // --------------------------------------------------------------------

  /// Sends a request built by [send]; on HTTP 401 it renews the access token
  /// once and sends it again. [send] must read [authenticatedHeaders] when
  /// called, e.g. `() => http.get(url, headers: AuthService.authenticatedHeaders)`.
  ///
  /// Many requests can call this at the same time: they share one renewal.
  /// * renewal worked -> the request is sent again with the new token;
  /// * the server refused the renewal -> the 401 answer is returned and
  ///   [sessionExpired] becomes true (the user must log in again);
  /// * the renewal could not reach the server -> this throws the network
  ///   error, the same way [send] does when there is no connection, so the
  ///   caller says "couldn't reach the server" and not "session expired".
  static Future<http.Response> sendAuthorized(Future<http.Response> Function() send) async {
    final response = await send();
    if (response.statusCode != 401 || _refreshToken == null) return response;
    final outcome = await _renewOnce();
    switch (outcome) {
      case _Renewal.renewed:
        return send();
      case _Renewal.rejected:
        return response;
      case _Renewal.unreachable:
        throw _lastRenewalError ?? http.ClientException('Could not reach the server.');
    }
  }

  static Future<_Renewal>? _refreshInFlight;
  static Object? _lastRenewalError;

  /// One renewal at a time: callers that arrive while it runs share it.
  static Future<_Renewal> _renewOnce() {
    return _refreshInFlight ??= _doRefresh().whenComplete(() => _refreshInFlight = null);
  }

  /// Renews the access token with the stored refresh token. Concurrent
  /// callers share one request. Returns false if there is no refresh token,
  /// the server rejects it (the user must log in again) or the server could
  /// not be reached.
  static Future<bool> refreshAccessToken() async {
    return (await _renewOnce()) == _Renewal.renewed;
  }

  static Future<_Renewal> _doRefresh() async {
    final refresh = _refreshToken;
    if (refresh == null) return _Renewal.rejected;
    try {
      final response = await http
          .post(
            Uri.parse('${ApiConstants.baseUrl}$_rolePrefix/token/refresh/'),
            headers: _jsonHeaders,
            body: jsonEncode({'refresh': refresh}),
          )
          .timeout(const Duration(seconds: 20));
      // A newer login or a logout happened while this was on its way.
      if (_refreshToken != refresh) return _Renewal.rejected;
      if (response.statusCode >= 500 || response.statusCode == 429) {
        // The server is having a problem, or too many phones ask at once (many
        // share one address on mobile data); the session itself may be fine.
        _lastRenewalError = http.ClientException('Server error (${response.statusCode}).');
        return _Renewal.unreachable;
      }
      if (response.statusCode != 200) {
        debugPrint('Token refresh rejected: HTTP ${response.statusCode}');
        sessionExpired.value = true;
        // Expired or revoked: the next app start must show Login.
        unawaited(_forgetStoredSession());
        return _Renewal.rejected;
      }
      final data = jsonDecode(response.body);
      final access = data is Map ? data['access']?.toString() : null;
      if (access == null || access.isEmpty) {
        sessionExpired.value = true;
        unawaited(_forgetStoredSession());
        return _Renewal.rejected;
      }
      authenticatedHeaders['Authorization'] = 'Bearer $access';
      final rotated = data['refresh']?.toString();
      if (rotated != null && rotated.isNotEmpty) _refreshToken = rotated;
      // The refresh token rotates: keep the saved copy current.
      unawaited(persistSession());
      return _Renewal.renewed;
    } catch (e) {
      debugPrint('Token refresh failed: ${e.runtimeType}');
      _lastRenewalError = e;
      return _Renewal.unreachable;
    }
  }

  // --------------------------------------------------------------------
  // Session
  // --------------------------------------------------------------------

  // --------------------------------------------------------------------
  // Saved session (stays logged in after closing the app or browser tab)
  // --------------------------------------------------------------------

  /// SharedPreferences key of the saved session (localStorage on web).
  static const String _sessionKey = 'fth_saved_session_v1';

  /// On: users stay logged in after closing the app or browser tab; only
  /// Logout or an expired/revoked session sends them back to Login.
  /// Set to false to make users log in every time the app opens (nothing
  /// about the session is then stored on the device).
  static const bool keepLoggedIn = true;

  /// Saves the current login (tokens, role and cached profile) on the
  /// device. Called after login and every token renewal. Only an explicit
  /// logout or a refused/expired token removes it.
  static Future<void> persistSession() async {
    if (!keepLoggedIn) return;
    final authorization = authenticatedHeaders['Authorization'];
    if (!isAuthenticated || authorization == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      // A logout (or another login) may have happened while waiting.
      if (!isAuthenticated || authenticatedHeaders['Authorization'] != authorization) return;
      await prefs.setString(
        _sessionKey,
        jsonEncode({
          'business': isBusinessSession,
          'logistics': isLogisticsSession,
          'authorization': authorization,
          'refresh': _refreshToken,
          'user': currentUserData,
        }),
      );
    } catch (e) {
      debugPrint('Could not save the session: ${e.runtimeType}');
    }
  }

  static Future<void> _forgetStoredSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_sessionKey);
    } catch (e) {
      debugPrint('Could not clear the saved session: ${e.runtimeType}');
    }
  }

  /// Restores the saved login when the app starts. Returns true for a bulk
  /// buyer session, false for a farmer or logistics session (see
  /// [isLogisticsSession]), or null when the user must log in. The access token is renewed right away; if the server refuses
  /// (expired / revoked / 401) the saved session is removed. When the server
  /// can't be reached the user stays logged in with the cached profile.
  static Future<bool?> restoreSession() async {
    if (!keepLoggedIn) {
      // Remove a session saved by an earlier version of the app.
      await _forgetStoredSession();
      return null;
    }
    Map<String, dynamic>? saved;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_sessionKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) saved = decoded;
    } catch (e) {
      debugPrint('Could not read the saved session: ${e.runtimeType}');
    }
    final authorization = saved?['authorization']?.toString();
    if (saved == null || authorization == null || authorization.isEmpty) {
      await _forgetStoredSession();
      return null;
    }

    _clearSession(forgetStored: false);
    final business = saved['business'] == true;
    final logistics = saved['logistics'] == true;
    isBusinessSession = business;
    isLogisticsSession = logistics;
    authenticatedHeaders['Authorization'] = authorization;
    final refresh = saved['refresh']?.toString();
    _refreshToken = (refresh == null || refresh.isEmpty) ? null : refresh;
    final user = saved['user'];
    currentUserData = user is Map ? Map<String, dynamic>.from(user) : <String, dynamic>{};
    isAuthenticated = true;

    if (_refreshToken != null) {
      // With a weak signal the app opens with the saved information; the
      // renewal goes on, and [sessionExpired] tells if it is refused.
      final outcome = await _renewOnce().timeout(startupWait, onTimeout: () => _Renewal.unreachable);
      if (outcome == _Renewal.rejected) {
        _clearSession();
        return null;
      }
    }

    // Refresh the cached profile in the background; failures are harmless.
    unawaited(_refreshProfileInBackground(business, logistics: logistics));
    return business;
  }

  static Future<void> _refreshProfileInBackground(bool business, {bool logistics = false}) async {
    try {
      final service = AuthService();
      if (logistics) {
        await service.fetchLogisticsProfile();
      } else if (business) {
        await service.fetchBusinessProfile();
      } else {
        await service.fetchFarmerProfileAndFarm();
      }
      await persistSession();
    } catch (e) {
      debugPrint('Profile refresh after restore failed: ${e.runtimeType}');
    }
  }

  /// Forgets the session held in memory (no request is sent) and, unless
  /// [forgetStored] is false, the copy saved on the device.
  static void _clearSession({bool forgetStored = true}) {
    if (forgetStored) {
      unawaited(_forgetStoredSession());
      // The saved lists belong to this account.
      unawaited(OfflineCache.clear());
      unawaited(UnsentMessages.clear());
      unawaited(DeliveryProof.clear());
    }
    authenticatedHeaders.remove('Authorization');
    _refreshToken = null;
    isAuthenticated = false;
    isBusinessSession = false;
    isLogisticsSession = false;
    currentUserData = null;
    sessionExpired.value = false;
  }

  /// Keeps the new tokens a password change answers with. The server cancels
  /// every token issued before the change, so without this the next request
  /// fails and the person is signed out. Removes the tokens from [body] so
  /// they never end up in the saved profile. Returns true if it kept any.
  static bool keepNewTokens(Map body) {
    final access = body.remove('access')?.toString();
    final refresh = body.remove('refresh')?.toString();
    if (access == null || access.isEmpty) return false;
    authenticatedHeaders['Authorization'] = 'Bearer $access';
    if (refresh != null && refresh.isNotEmpty) _refreshToken = refresh;
    unawaited(persistSession());
    return true;
  }

  /// Starts a farmer session from tokens the server just gave, e.g. after
  /// account recovery. The profile is not loaded.
  static void adoptSession({required String access, String? refresh}) {
    _clearSession();
    authenticatedHeaders['Authorization'] = 'Bearer $access';
    if (refresh != null && refresh.isNotEmpty) _refreshToken = refresh;
    isAuthenticated = true;
    // Not saved on the device: recovery sessions are short-lived.
  }

  /// Logs out on the server (best effort) and clears every piece of session
  /// state held here. Callers should also reset their own screens/providers.
  Future<void> logout() async {
    // The session is forgotten first, so a login that starts while the
    // server is still answering this logout is never wiped by it.
    final refresh = _refreshToken;
    final headers = Map<String, String>.from(authenticatedHeaders);
    final prefix = _rolePrefix;
    _clearSession();
    RatingsDue.reset();
    MapPinsService.reset();
    unawaited(PhoneAlerts.instance.clear());

    if (refresh != null && headers.containsKey('Authorization')) {
      try {
        await http
            .post(
              Uri.parse('${ApiConstants.baseUrl}$prefix/logout/'),
              headers: headers,
              body: jsonEncode({'refresh': refresh}),
            )
            .timeout(const Duration(seconds: 10));
      } catch (e) {
        debugPrint('Server logout failed (session cleared locally anyway): ${e.runtimeType}');
      }
    }
  }

  // --------------------------------------------------------------------
  // Login
  // --------------------------------------------------------------------

  /// Counts login attempts, so an answer that arrives after the user left
  /// the login screen (or started another login) is thrown away.
  static int _loginAttempt = 0;

  /// Called when the user leaves the login screen while a login is still
  /// waiting for the server: the late answer will be ignored and no session
  /// is kept.
  static void cancelPendingLogin() {
    _loginAttempt++;
    _clearSession();
  }

  /// True when [identifier] looks like a phone number or an email address
  /// rather than a username. The server only knows usernames at login.
  static bool looksLikePhoneOrEmail(String identifier) {
    final text = identifier.trim();
    if (text.contains('@')) return true;
    final digits = text.replaceAll(RegExp(r'[\s\-+()]'), '');
    return RegExp(r'^\d{10,12}$').hasMatch(digits);
  }

  static LoginResult _cancelledLogin() => LoginResult(
        success: false,
        statusCode: 0,
        errorMessage: '',
        failure: AuthFailure.cancelled,
      );

  /// Real backend login. The server finds the account by USERNAME only.
  /// Farmers authenticate against /api/farmers/login/; bulk buyers
  /// ([asBusiness]) against /api/businesses/login/, whose token is required
  /// for the buyer endpoints such as /api/businesses/listings/.
  ///
  /// Logistics managers ([asLogistics]) log in at /api/movers/login/.
  Future<LoginResult> login(
    String identifier,
    String password, {
    bool asBusiness = false,
    bool asLogistics = false,
  }) async {
    final cleanId = identifier.trim();
    final cleanPassword = password.trim();

    if (cleanId.isEmpty || cleanPassword.isEmpty) {
      return LoginResult(
        success: false,
        statusCode: 400,
        errorMessage: 'Please enter your username and password.',
        failure: AuthFailure.emptyFields,
      );
    }

    final url = Uri.parse(
      '${ApiConstants.baseUrl}${asLogistics ? ApiConstants.loginLogisticsEndpoint : (asBusiness ? ApiConstants.loginBusinessEndpoint : ApiConstants.loginEndpoint)}',
    );
    // Never carry a previous account's token into a new login.
    _clearSession();
    isBusinessSession = asBusiness && !asLogistics;
    isLogisticsSession = asLogistics;
    final attempt = ++_loginAttempt;
    bool cancelled() => attempt != _loginAttempt;
    // Nothing typed by the user is logged: not the username, not the password.
    debugPrint('--- [LOGIN REQUEST] POST $url');

    try {
      final response = await http
          .post(
            url,
            headers: _jsonHeaders,
            body: jsonEncode({'username': cleanId, 'password': cleanPassword}),
          )
          .timeout(loginTimeout);
      if (cancelled()) return _cancelledLogin();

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
          debugPrint('Error parsing login response JSON: ${jsonErr.runtimeType}');
        }

        currentUserData = userPayload;

        if (asLogistics) {
          await fetchLogisticsProfile();
          if (!cancelled()) {
            currentUserData ??= {};
            currentUserData!['role'] ??= 'Logistics_Manager';
          }
        } else if (asBusiness) {
          await fetchBusinessProfile();
          if (!cancelled()) {
            currentUserData ??= {};
            currentUserData!['role'] ??= 'Business';
          }
        } else {
          // Immediately fetch full profile and farm details from /api/farmers/me/ & /api/farmers/farms/
          await fetchFarmerProfileAndFarm();
        }
        if (cancelled()) {
          // The user left while the profile was loading. Unless a newer
          // login has finished since, nothing of this one is kept.
          if (!isAuthenticated) currentUserData = null;
          return _cancelledLogin();
        }

        // Stay logged in after the app or browser tab is closed.
        await persistSession();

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

        // What the server itself said, e.g. "Account verification is
        // required before login." The login screen decides what to do with it.
        final serverDetail = _serverMessage(response.body) ?? '';
        String message = serverDetail.isNotEmpty ? serverDetail : 'The server refused the login.';
        AuthFailure failure = AuthFailure.rejected;

        if (response.statusCode == 400 || response.statusCode == 401) {
          failure = AuthFailure.wrongCredentials;
          message = 'Wrong username or password. Use the username you chose at sign-up, not your phone number.';
          if (looksLikePhoneOrEmail(cleanId)) {
            message += '\nA phone number or email can\'t be used to log in yet.';
          }
        } else if (response.statusCode == 403) {
          failure = AuthFailure.forbidden;
          if (serverDetail.isEmpty) message = 'This account can\'t log in here yet.';
        } else if (response.statusCode >= 500) {
          failure = AuthFailure.serverError;
          message = 'The server had a problem (${response.statusCode}). Please try again in a minute.';
        } else if (response.statusCode == 404) {
          failure = AuthFailure.serverError;
          message = 'The server had a problem (404). Please try again in a minute.';
        }

        return LoginResult(
          success: false,
          statusCode: response.statusCode,
          errorMessage: message,
          failure: failure,
          serverDetail: serverDetail,
          serverCode: _serverCode(response.body),
        );
      }
    } catch (e) {
      debugPrint('Login Request Exception: ${e.runtimeType}');
      if (cancelled()) return _cancelledLogin();
      isAuthenticated = false;
      currentUserData = null;
      final failure = _networkFailure(e);
      return LoginResult(
        success: false,
        statusCode: 0,
        errorMessage: _networkMessage(failure),
        failure: failure,
      );
    }
  }

  /// A request that never got an answer: slow (sleeping) server or no internet?
  static AuthFailure _networkFailure(Object error) {
    if (error is TimeoutException) return AuthFailure.serverStarting;
    if (error is SocketException || error is http.ClientException) return AuthFailure.noInternet;
    return AuthFailure.serverError;
  }

  static String _networkMessage(AuthFailure failure) {
    switch (failure) {
      case AuthFailure.serverStarting:
        return 'The server is starting up. Please wait a minute and try again.';
      case AuthFailure.noInternet:
        return 'No internet connection. Please check your data or Wi-Fi and try again.';
      default:
        return 'The server sent an unexpected answer. Please try again in a minute.';
    }
  }

  /// The error's `code`, or '' when the answer has none.
  static String _serverCode(String body) {
    try {
      final decoded = jsonDecode(body);
      final code = decoded is Map ? decoded['code'] : null;
      return code is String ? code : '';
    } catch (_) {
      return '';
    }
  }

  /// The readable part of an error answer: "detail"/"error"/"message", or
  /// the field errors ("new password: This password is too common.").
  /// Null when the body is not JSON (for example an HTML error page).
  static String? _serverMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final direct = decoded['detail'] ?? decoded['error'] ?? decoded['message'];
      if (direct != null) return direct.toString();
      final parts = <String>[];
      decoded.forEach((key, value) {
        if (key == 'code') return;
        final text = value is List ? value.join(' ') : value?.toString() ?? '';
        if (text.isEmpty) return;
        parts.add(key == 'non_field_errors' ? text : '${key.toString().replaceAll('_', ' ')}: $text');
      });
      return parts.isEmpty ? null : parts.join('\n');
    } catch (_) {
      return null;
    }
  }

  // --------------------------------------------------------------------
  // Verification codes and account recovery
  // --------------------------------------------------------------------

  /// Asks the FTH team for a new mailed code for a farmer.
  /// [purpose] is 'verification' (account not verified yet) or 'recovery'
  /// (forgotten password). The server always answers 202, whether or not it
  /// found the account, so success only means "the request was received".
  Future<AccountActionResult> requestFarmerCode({
    required String phoneNumber,
    required String firstName,
    required String lastName,
    String purpose = 'verification',
  }) async {
    // The server compares the number letter for letter with the one saved
    // at sign-up, so every way it may have been saved is sent.
    final phones = RegistrationService.phMobileVariants(phoneNumber);
    if (phones.isEmpty) {
      return const AccountActionResult.failed(
        AuthFailure.invalidPhone,
        'Please enter the mobile number you used at sign-up (for example 09171234567).',
      );
    }
    try {
      for (final phone in phones) {
        final response = await http
            .post(
              Uri.parse('${ApiConstants.baseUrl}${ApiConstants.farmerCodeRequestsEndpoint}'),
              headers: _jsonHeaders,
              body: jsonEncode({
                'phone_number': phone,
                'first_name': firstName.trim(),
                'last_name': lastName.trim(),
                'purpose': purpose,
              }),
            )
            .timeout(loginTimeout);
        debugPrint('Farmer code request ($purpose) status: ${response.statusCode}');
        if (response.statusCode < 200 || response.statusCode >= 300) {
          return _refused(response);
        }
      }
      return const AccountActionResult.ok();
    } catch (e) {
      debugPrint('Farmer code request failed: ${e.runtimeType}');
      final failure = _networkFailure(e);
      return AccountActionResult.failed(failure, _networkMessage(failure));
    }
  }

  /// Asks the FTH team for a new mailed code for a bulk buyer. The server
  /// needs the username and password and always answers 202.
  /// Asks the FTH team for a new mailed code for a logistics manager
  /// (POST /api/movers/code-requests/, username and password).
  Future<AccountActionResult> requestLogisticsCode({
    required String username,
    required String password,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('${ApiConstants.baseUrl}${ApiConstants.logisticsCodeRequestsEndpoint}'),
            headers: _jsonHeaders,
            body: jsonEncode({'username': username.trim(), 'password': password}),
          )
          .timeout(loginTimeout);
      debugPrint('Logistics code request status: ${response.statusCode}');
      if (response.statusCode < 200 || response.statusCode >= 300) return _refused(response);
      return const AccountActionResult.ok();
    } catch (e) {
      debugPrint('Logistics code request failed: ${e.runtimeType}');
      final failure = _networkFailure(e);
      return AccountActionResult.failed(failure, _networkMessage(failure));
    }
  }

  Future<AccountActionResult> requestBusinessCode({
    required String username,
    required String password,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('${ApiConstants.baseUrl}${ApiConstants.businessCodeRequestsEndpoint}'),
            headers: _jsonHeaders,
            body: jsonEncode({'username': username.trim(), 'password': password}),
          )
          .timeout(loginTimeout);
      debugPrint('Business code request status: ${response.statusCode}');
      if (response.statusCode < 200 || response.statusCode >= 300) return _refused(response);
      return const AccountActionResult.ok();
    } catch (e) {
      debugPrint('Business code request failed: ${e.runtimeType}');
      final failure = _networkFailure(e);
      return AccountActionResult.failed(failure, _networkMessage(failure));
    }
  }

  /// Forgot password, step 2: the farmer's phone number and the mailed
  /// recovery code give a session back (POST /api/farmers/recover/). On
  /// success the session is active and [setNewFarmerPassword] can be called.
  Future<AccountActionResult> recoverFarmerAccount({
    required String phoneNumber,
    required String code,
  }) async {
    final phones = RegistrationService.phMobileVariants(phoneNumber);
    if (phones.isEmpty) {
      return const AccountActionResult.failed(
        AuthFailure.invalidPhone,
        'Please enter the mobile number you used at sign-up (for example 09171234567).',
      );
    }
    String refusal = 'The recovery code is invalid or expired.';
    try {
      for (final phone in phones) {
        final response = await http
            .post(
              Uri.parse('${ApiConstants.baseUrl}${ApiConstants.farmerRecoverEndpoint}'),
              headers: _jsonHeaders,
              body: jsonEncode({'phone_number': phone, 'verification_code': code.trim().toUpperCase()}),
            )
            .timeout(loginTimeout);
        // The answer holds tokens, so only the status is logged.
        debugPrint('Farmer recover status: ${response.statusCode}');
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final access = data is Map ? data['access']?.toString() : null;
          if (access == null || access.isEmpty) {
            return AccountActionResult.failed(AuthFailure.serverError, _networkMessage(AuthFailure.serverError));
          }
          adoptSession(access: access, refresh: data['refresh']?.toString());
          return const AccountActionResult.ok();
        }
        if (response.statusCode >= 500) return _refused(response);
        // 400: wrong code, or the number is saved in another format. Try the next one.
        refusal = _serverMessage(response.body) ?? refusal;
      }
      return AccountActionResult.failed(AuthFailure.rejected, refusal);
    } catch (e) {
      debugPrint('Farmer recover failed: ${e.runtimeType}');
      final failure = _networkFailure(e);
      return AccountActionResult.failed(failure, _networkMessage(failure));
    }
  }

  /// Forgot password, step 3: saves a new password for the farmer whose
  /// session [recoverFarmerAccount] opened (PATCH /api/farmers/me/).
  Future<AccountActionResult> setNewFarmerPassword(String newPassword) async {
    try {
      final response = await sendAuthorized(
        () => http.patch(
          Uri.parse('${ApiConstants.baseUrl}${ApiConstants.farmerMeEndpoint}'),
          headers: authenticatedHeaders,
          body: jsonEncode({'new_password': newPassword}),
        ),
      ).timeout(loginTimeout);
      debugPrint('Set new password status: ${response.statusCode}');
      if (response.statusCode == 200) {
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map) keepNewTokens(decoded);
        } catch (_) {}
        return const AccountActionResult.ok();
      }
      if (response.statusCode == 401 || response.statusCode == 403) {
        return const AccountActionResult.failed(
          AuthFailure.forbidden,
          'Your recovery session has ended. Please enter your code again.',
        );
      }
      return _refused(response);
    } catch (e) {
      debugPrint('Set new password failed: ${e.runtimeType}');
      final failure = _networkFailure(e);
      return AccountActionResult.failed(failure, _networkMessage(failure));
    }
  }

  static AccountActionResult _refused(http.Response response) {
    if (response.statusCode >= 500) {
      return AccountActionResult.failed(
        AuthFailure.serverError,
        'The server had a problem (${response.statusCode}). Please try again in a minute.',
      );
    }
    return AccountActionResult.failed(
      AuthFailure.rejected,
      _serverMessage(response.body) ?? 'The server refused the request (HTTP ${response.statusCode}).',
    );
  }

  // --------------------------------------------------------------------
  // Profile
  // --------------------------------------------------------------------

  /// Fetches the logged-in logistics manager's profile from
  /// GET /api/movers/me/ (name, username, phone and their company under
  /// "organization"). Failures are non-fatal: the login payload is kept.
  Future<Map<String, dynamic>?> fetchLogisticsProfile() async {
    try {
      final response = await sendAuthorized(
        () => http.get(
          Uri.parse('${ApiConstants.baseUrl}${ApiConstants.logisticsMeEndpoint}'),
          headers: authenticatedHeaders,
        ),
      ).timeout(profileTimeout);
      debugPrint('GET /api/movers/me/ Status Code: ${response.statusCode}');
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          currentUserData = {...?currentUserData, ...decoded};
        }
      }
    } catch (e) {
      debugPrint('fetchLogisticsProfile Exception: ${e.runtimeType}');
    }
    return currentUserData;
  }

  /// Fetches the logged-in bulk buyer's profile from GET /api/businesses/me/.
  /// Failures are non-fatal: the login payload is kept.
  /// Why the last [fetchBusinessProfile] failed, or null when it worked.
  static String? lastBusinessProfileError;

  Future<Map<String, dynamic>?> fetchBusinessProfile() async {
    lastBusinessProfileError = null;
    try {
      final response = await sendAuthorized(
        () => http.get(
          Uri.parse('${ApiConstants.baseUrl}${ApiConstants.businessMeEndpoint}'),
          headers: authenticatedHeaders,
        ),
      ).timeout(profileTimeout);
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
      } else {
        lastBusinessProfileError = ApiErrors.fromResponse(response, 'Couldn\'t load your account details.');
      }
    } catch (e) {
      debugPrint('fetchBusinessProfile Exception: ${e.runtimeType}');
      lastBusinessProfileError = ApiErrors.fromException(e);
    }
    return currentUserData;
  }

  /// Fetches real farmer profile from GET /api/farmers/me/ and GET /api/farmers/farms/
  Future<Map<String, dynamic>?> fetchFarmerProfileAndFarm() async {
    try {
      final meUrl = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.farmerMeEndpoint}');

      final meResponse = await sendAuthorized(
        () => http.get(meUrl, headers: authenticatedHeaders),
      ).timeout(profileTimeout);

      // The bodies hold the farmer's name, phone and farm address, so only
      // the status codes are logged.
      debugPrint('GET /api/farmers/me/ Status Code: ${meResponse.statusCode}');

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

        final farmResponse = await sendAuthorized(
          () => http.get(farmUrl, headers: authenticatedHeaders),
        ).timeout(profileTimeout);

        debugPrint('GET /api/farmers/farms/ Status Code: ${farmResponse.statusCode}');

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
        debugPrint('Farm API error: ${farmErr.runtimeType}');
      }

      if (profileData.isNotEmpty) {
        currentUserData = profileData;
      }
      return currentUserData;
    } catch (e) {
      debugPrint('fetchFarmerProfileAndFarm Exception: ${e.runtimeType}');
      return currentUserData;
    }
  }

  /// The last 10 digits of a phone number ("9171234567"), so +63917...,
  /// 63917... and 0917... compare as the same number.
  static String _phoneTail(String? phone) {
    final digits = (phone ?? '').replaceAll(RegExp(r'\D'), '');
    return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  }

  /// Updates the farmer's name and username via PATCH /api/farmers/me/.
  ///
  /// That endpoint can NOT change the mobile number (the server ignores it),
  /// so the number is not sent. When [phoneNumber] differs from the number
  /// on the account, the result has `phoneChangeIgnored: true` and the
  /// message says so, even though the rest was saved (`success: true`).
  Future<({bool success, String message, Map<String, dynamic>? updatedUser, bool phoneChangeIgnored})> updateCngFarmerProfile({
    required String fullName,
    required String username,
    required String phoneNumber,
  }) async {
    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.farmerMeEndpoint}');

    final savedPhone = (currentUserData?['phone_number'] ?? currentUserData?['phone'])?.toString();
    final typedTail = _phoneTail(phoneNumber);
    final phoneChangeIgnored = typedTail.isNotEmpty && typedTail != _phoneTail(savedPhone);
    const phoneNotice = 'Your mobile number can\'t be changed in the app yet.';

    // Only the fields the server accepts on this endpoint.
    final name = fullName.trim();
    final payload = {
      if (name.isNotEmpty) 'first_name': name.split(' ').first,
      if (name.isNotEmpty && name.contains(' ')) 'last_name': name.split(' ').sublist(1).join(' '),
      if (username.trim().isNotEmpty) 'username': username.trim(),
    };

    try {
      final response = await sendAuthorized(
        () => http.patch(url, headers: authenticatedHeaders, body: jsonEncode(payload)),
      ).timeout(profileTimeout);

      // The body holds the farmer's personal details: only the status is logged.
      debugPrint('PATCH /api/farmers/me/ Status: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201 || response.statusCode == 204) {
        if (currentUserData != null) {
          currentUserData!['full_name'] = name;
          currentUserData!['name'] = name;
          currentUserData!['username'] = username.trim();
        }
        await fetchFarmerProfileAndFarm();
        return (
          success: true,
          message: phoneChangeIgnored ? 'Profile updated. $phoneNotice' : 'Profile updated successfully.',
          updatedUser: currentUserData,
          phoneChangeIgnored: phoneChangeIgnored,
        );
      } else {
        // The server refused the change: keep the saved profile as it is and
        // pass the server's reason on, instead of pretending it was saved.
        String? msg;
        if (response.statusCode == 401 || response.statusCode == 403) {
          // Checked before the body: its own text is technical
          // ("Given token not valid for any token type").
          msg = 'Your session has expired. Please log in again.';
        } else if (response.statusCode >= 500) {
          msg = 'The server had a problem (HTTP ${response.statusCode}). Please try again.';
        } else {
          msg = _serverMessage(response.body);
        }
        return (
          success: false,
          message: msg ?? 'The server didn\'t save your changes (HTTP ${response.statusCode}). Please try again.',
          updatedUser: currentUserData,
          phoneChangeIgnored: phoneChangeIgnored,
        );
      }
    } catch (e) {
      debugPrint('updateCngFarmerProfile Exception: ${e.runtimeType}');
      return (
        success: false,
        message: 'Couldn\'t reach the server, so your changes were not saved. Check your connection and try again.',
        updatedUser: currentUserData,
        phoneChangeIgnored: phoneChangeIgnored,
      );
    }
  }
}

/// How an attempt to renew the access token ended.
enum _Renewal { renewed, rejected, unreachable }
