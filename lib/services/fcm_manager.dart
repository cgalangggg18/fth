import 'package:flutter/foundation.dart';
import 'notification_service.dart';

/// Placeholder for Firebase Cloud Messaging (push notifications while the
/// app is closed). Not set up yet: there is no firebase_core /
/// firebase_messaging package, no google-services.json and no Gradle
/// plugin, and the backend has no device-token route or push sender. Until
/// then the app shows in-app notifications only (see NotificationService)
/// and nothing here is called.
class FcmManager {
  static final FcmManager _instance = FcmManager._internal();
  factory FcmManager() => _instance;
  FcmManager._internal();

  bool _isInitialized = false;

  /// Gets the device token and registers it with the backend. Does nothing
  /// while [getDeviceToken] has no real token to give.
  Future<void> initialize({
    Function(Map<String, dynamic> data)? onNotificationTapped,
  }) async {
    if (_isInitialized) return;
    _isInitialized = true;

    try {
      final token = await getDeviceToken();
      if (token != null && token.isNotEmpty) {
        await NotificationService.registerDeviceToken(token);
      } else {
        debugPrint('Push notifications are not set up (no Firebase); using in-app notifications only.');
      }
    } catch (e) {
      debugPrint('FCM initialization failed: $e');
    }
  }

  /// The FCM device token, or null. Always null until Firebase is added:
  /// a made-up token would only be rejected by the push service.
  Future<String?> getDeviceToken() async => null;

  /// Format role-specific harvest reminder text
  static String formatHarvestMessage({
    required String cropName,
    required bool isFarmer,
  }) {
    if (isFarmer) {
      return 'Your $cropName is expected to be harvested this month.';
    } else {
      return '$cropName is expected to be available from local farms this month.';
    }
  }
}
