import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/notification_model.dart';
import 'api_constants.dart';
import 'auth_service.dart';

import 'crop_service.dart';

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

    // Fallback notifications based on farmer's actual inputted crops if list is empty
    if (_notifications.isEmpty) {
      await _loadDefaultSampleNotifications();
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

  Future<void> _loadDefaultSampleNotifications() async {
    if (CropService.savedCrops.isEmpty) {
      await CropService.loadCrops();
    }

    final savedCrops = CropService.savedCrops;

    if (savedCrops.isEmpty) {
      _notifications = [
        NotificationModel(
          id: 'n_welcome',
          title: '🌾 Welcome to AgriGrow',
          message: 'Add your first crop in the dashboard to start receiving automated harvest reminders and growth stage updates.',
          type: 'general',
          isRead: false,
          createdAt: DateTime.now(),
        ),
      ];
    } else {
      final List<NotificationModel> generated = [];

      for (int i = 0; i < savedCrops.length; i++) {
        final crop = savedCrops[i];

        // 1. Harvest Reminder
        generated.add(
          NotificationModel(
            id: 'n_harvest_${crop.id}_$i',
            title: '🌾 Harvest Month Reminder',
            message: 'Your ${crop.name} is scheduled for harvest (${crop.harvestPeriod}). Expected harvest date is ${_formatDate(crop.harvestDate)}.',
            type: 'harvest',
            cropId: crop.id,
            isRead: false,
            createdAt: DateTime.now().subtract(Duration(hours: 2 * (i + 1))),
          ),
        );

        // 2. Growth Stage / Planting Schedule
        generated.add(
          NotificationModel(
            id: 'n_stage_${crop.id}_$i',
            title: '🌱 Growth Stage Update',
            message: 'Your ${crop.name} crop calendar has reached ${crop.growthStage} stage.',
            type: 'general',
            cropId: crop.id,
            isRead: i > 0,
            createdAt: DateTime.now().subtract(Duration(hours: 6 * (i + 1))),
          ),
        );

        // 3. Stock / Inventory Alert if stock exists
        if (crop.stockQuantity > 0) {
          generated.add(
            NotificationModel(
              id: 'n_stock_${crop.id}_$i',
              title: '📦 Active Crop Inventory',
              message: '${crop.name} (Batch #${crop.batchNumber.isNotEmpty ? crop.batchNumber : "1"}) currently has ${crop.stockQuantity} ${crop.unit} available stock.',
              type: 'harvest',
              cropId: crop.id,
              isRead: true,
              createdAt: DateTime.now().subtract(Duration(days: i + 1)),
            ),
          );
        }
      }

      _notifications = generated;
    }
    notifyListeners();
  }

  String _formatDate(DateTime date) {
    final months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[date.month - 1]} ${date.year}';
  }
}
