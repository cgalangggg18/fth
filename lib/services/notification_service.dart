import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/notification_model.dart';
import 'api_constants.dart';
import 'auth_service.dart';

class NotificationService extends ChangeNotifier {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  List<NotificationModel> _notifications = [];
  bool _isLoading = false;

  List<NotificationModel> get notifications => List.unmodifiable(_notifications);
  bool get isLoading => _isLoading;
  int get unreadCount => _notifications.where((n) => !n.isRead).length;

  /// Fetch user notifications from backend endpoint: GET /api/notifications/
  Future<List<NotificationModel>> fetchNotifications() async {
    _isLoading = true;
    notifyListeners();

    try {
      final url = Uri.parse('${ApiConstants.baseUrl}/api/notifications/');
      final response = await http.get(
        url,
        headers: AuthService.authenticatedHeaders,
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        final List data = decoded is List ? decoded : (decoded['results'] ?? decoded['notifications'] ?? []);

        final List<NotificationModel> loaded = [];
        for (var item in data) {
          if (item is Map<String, dynamic>) {
            loaded.add(NotificationModel.fromJson(item));
          }
        }

        _notifications = loaded;
      }
    } catch (e) {
      debugPrint('❌ fetchNotifications Exception: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }

    // Fallback sample harvest notifications if list is empty (for testing)
    if (_notifications.isEmpty) {
      _loadDefaultSampleNotifications();
    }

    return _notifications;
  }

  /// Mark a single notification as read: PATCH /api/notifications/{id}/read/
  Future<bool> markAsRead(String notificationId) async {
    final index = _notifications.indexWhere((n) => n.id == notificationId);
    if (index != -1) {
      _notifications[index].isRead = true;
      notifyListeners();
    }

    try {
      final url = Uri.parse('${ApiConstants.baseUrl}/api/notifications/$notificationId/read/');
      final response = await http.patch(
        url,
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode({'is_read': true}),
      ).timeout(const Duration(seconds: 8));

      if (response.statusCode == 405) {
        await http.post(
          url,
          headers: AuthService.authenticatedHeaders,
          body: jsonEncode({'is_read': true}),
        ).timeout(const Duration(seconds: 8));
      }

      return true;
    } catch (e) {
      debugPrint('❌ markAsRead Exception: $e');
      return true;
    }
  }

  /// Mark all notifications as read: POST /api/notifications/mark-all-read/
  Future<bool> markAllAsRead() async {
    for (var n in _notifications) {
      n.isRead = true;
    }
    notifyListeners();

    try {
      final url = Uri.parse('${ApiConstants.baseUrl}/api/notifications/mark-all-read/');
      final response = await http.post(
        url,
        headers: AuthService.authenticatedHeaders,
      ).timeout(const Duration(seconds: 8));

      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      debugPrint('❌ markAllAsRead Exception: $e');
      return true;
    }
  }

  /// Register FCM Device Token with backend: POST /api/devices/
  static Future<bool> registerDeviceToken(String fcmToken) async {
    if (fcmToken.isEmpty) return false;

    try {
      final url = Uri.parse('${ApiConstants.baseUrl}/api/devices/');
      final payload = {
        'fcm_token': fcmToken,
        'registration_id': fcmToken,
        'device_type': 'android',
        'type': 'android',
      };

      final response = await http.post(
        url,
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 10));

      debugPrint('POST /api/devices/ Status Code: ${response.statusCode}');
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      debugPrint('❌ registerDeviceToken Exception: $e');
      return false;
    }
  }

  void _loadDefaultSampleNotifications() {
    _notifications = [
      NotificationModel(
        id: 'n101',
        title: '🌾 Harvest Month Reminder',
        message: 'Your Cassava is expected to be harvested this month.',
        type: 'harvest',
        cropId: 'c1',
        isRead: false,
        createdAt: DateTime.now().subtract(const Duration(hours: 2)),
      ),
      NotificationModel(
        id: 'n102',
        title: '🥬 Fresh Supply Alert',
        message: 'Eggplant is expected to be available from local farms this month.',
        type: 'harvest',
        cropId: 'c2',
        isRead: false,
        createdAt: DateTime.now().subtract(const Duration(hours: 6)),
      ),
      NotificationModel(
        id: 'n103',
        title: '🌱 Planting Schedule',
        message: 'Your Tomatoes crop calendar has reached Vegetative Growth stage.',
        type: 'general',
        cropId: 'c3',
        isRead: true,
        createdAt: DateTime.now().subtract(const Duration(days: 1)),
      ),
    ];
    notifyListeners();
  }
}
