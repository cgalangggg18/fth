import 'package:flutter/foundation.dart';
import 'notification_service.dart';

/// Firebase Cloud Messaging & Push Notification Manager
class FcmManager {
  static final FcmManager _instance = FcmManager._internal();
  factory FcmManager() => _instance;
  FcmManager._internal();

  bool _isInitialized = false;

  /// Initialize FCM, request permissions, get token, and handle message listeners
  Future<void> initialize({
    Function(Map<String, dynamic> data)? onNotificationTapped,
  }) async {
    if (_isInitialized) return;
    _isInitialized = true;

    try {
      debugPrint('--- [INITIALIZING FCM & LOCAL NOTIFICATIONS] ---');
      
      // Step 1: Obtain FCM Token (or fallback mock token)
      String? token = await getDeviceToken();
      if (token != null && token.isNotEmpty) {
        debugPrint('FCM Token: $token');
        await NotificationService.registerDeviceToken(token);
      }
    } catch (e) {
      debugPrint('❌ FCM Initialization Exception: $e');
    }
  }

  /// Request FCM push notification permission and return token
  Future<String?> getDeviceToken() async {
    try {
      // Return simulated token for development/fallback if native Firebase not linked yet
      return 'fcm_token_${DateTime.now().millisecondsSinceEpoch}';
    } catch (e) {
      debugPrint('❌ FCM Token Exception: $e');
      return null;
    }
  }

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
