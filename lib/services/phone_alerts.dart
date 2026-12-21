import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/notification_model.dart';
import 'auth_service.dart';
import 'notification_service.dart';

/// Shows new inbox items in the phone's notification bar while the app is
/// open or in the background. No Firebase: the app itself checks the server
/// inbox, so nothing shows once the phone closes the app. Real push
/// (`devices/`) replaces this once the team's Firebase is set up.
///
/// Android and iOS only; on web, desktop and in tests every call does
/// nothing.
class PhoneAlerts with WidgetsBindingObserver {
  PhoneAlerts._();

  static final PhoneAlerts instance = PhoneAlerts._();

  /// How often the inbox is checked while the app is in the background.
  static const Duration backgroundEvery = Duration(seconds: 60);

  static const String _prefKey = 'phone_alerts_on';
  static const String _channelId = 'anihatid_updates';
  static const String _channelName = 'Order updates';

  /// At most this many items get their own notification at once; the rest
  /// are summed up in one.
  static const int maxAtOnce = 3;

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _started = false;
  bool _enabled = true;
  bool _background = false;
  Timer? _timer;
  int _nextId = 1;

  /// The unread count seen at the last background check.
  int? _lastUnread;

  /// Set by the app: opens the notifications list of [role] when a phone
  /// notification is tapped.
  void Function(String role)? onTap;

  /// False when the user switched it off in Settings.
  bool get enabled => _enabled;

  /// True on the phones this works on.
  static bool get supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// Called once from main(). Safe to call more than once.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_prefKey) ?? true;
    } catch (_) {}
    NotificationService.onFreshServerItems = _onFresh;
    if (!supported) return;
    WidgetsBinding.instance.addObserver(this);
    try {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      );
      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: (r) {
          final role = r.payload;
          if (role != null && role.isNotEmpty) onTap?.call(role);
        },
      );
      _ready = true;
    } catch (e) {
      debugPrint('Phone notifications are not available: $e');
    }
  }

  /// Asks for the notification permission (Android 13+ and iOS). Called
  /// when a dashboard opens; the phone asks only once.
  Future<void> askPermission() async {
    if (!_ready || !_enabled) return;
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (e) {
      debugPrint('Couldn\'t ask for the notification permission: $e');
    }
  }

  /// Switches phone notifications on or off (stored on the phone).
  Future<void> setEnabled(bool on) async {
    _enabled = on;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, on);
    } catch (_) {}
    if (on) {
      await askPermission();
      if (_background) _startTimer();
    } else {
      _timer?.cancel();
      _timer = null;
      await clear();
    }
  }

  /// Removes AniHatid's notifications from the bar (e.g. on logout).
  Future<void> clear() async {
    _timer?.cancel();
    _timer = null;
    if (!_ready) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }

  /// The inbox of the role that is logged in.
  static NotificationService? get currentService {
    if (!AuthService.isAuthenticated) return null;
    if (AuthService.isLogisticsSession) return NotificationService.mover;
    if (AuthService.isBusinessSession) return NotificationService.buyer;
    return NotificationService.instance;
  }

  /// The items worth a phone notification: new unread server items of the
  /// role that is logged in. Public for tests.
  static List<NotificationModel> worthShowing(String role, List<NotificationModel> fresh) {
    final current = currentService;
    if (current == null || current.role != role) return const [];
    return [for (final n in fresh) if (!n.isRead && n.title.trim().isNotEmpty) n];
  }

  void _onFresh(String role, List<NotificationModel> fresh) {
    if (!_ready || !_enabled) return;
    final items = worthShowing(role, fresh);
    if (items.isEmpty) return;
    unawaited(_show(role, items));
  }

  Future<void> _show(String role, List<NotificationModel> items) async {
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: 'New orders, deliveries, messages and other updates.',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(),
    );
    try {
      final shown = items.take(maxAtOnce).toList();
      for (final n in shown) {
        await _plugin.show(_nextId++, n.title, n.message, details, payload: role);
      }
      final rest = items.length - shown.length;
      if (rest > 0) {
        await _plugin.show(
          _nextId++,
          'AniHatid',
          rest == 1 ? '1 more update. Open the app to see it.' : '$rest more updates. Open the app to see them.',
          details,
          payload: role,
        );
      }
    } catch (e) {
      debugPrint('Couldn\'t show a phone notification: $e');
    }
  }

  // --- Checking the inbox while in the background -------------------------

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _background = true;
      _startTimer();
    } else if (state == AppLifecycleState.resumed) {
      _background = false;
      _timer?.cancel();
      _timer = null;
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = null;
    _lastUnread = null;
    if (!_enabled || !_ready) return;
    _timer = Timer.periodic(backgroundEvery, (_) {
      // The dashboards stop their own checks in the background; only the
      // inbox is loaded here (new items show through [_onFresh]).
      final service = currentService;
      if (service == null) return;
      unawaited(_check(service));
    });
  }

  /// Asks for the unread count first (a small answer) and loads the inbox
  /// only when it changed, or when the count can't be had.
  Future<void> _check(NotificationService service) async {
    final n = await service.fetchUnreadCount();
    if (n != null && n == _lastUnread) return;
    _lastUnread = n;
    await service.syncServer();
  }
}
