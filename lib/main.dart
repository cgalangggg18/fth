import 'package:flutter/foundation.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:http/http.dart' as http;
import 'services/offline_cache.dart';
import 'widgets/offline_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'localization/app_localizations.dart';
import 'providers/locale_provider.dart';
import 'providers/user_provider.dart';
import 'providers/farmer_registration_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/cart_provider.dart';
import 'providers/order_provider.dart';
import 'screens/session_gate.dart';
import 'screens/ratings/rate_orders_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/buyer_dashboard/buyer_order_notifications.dart' show buyerNotificationPalette;
import 'services/notification_service.dart';
import 'services/phone_alerts.dart';

// Every request goes through the weak-signal client: when the internet
// drops, lists show their last saved copy instead of an error. The whole
// start runs inside it, so Flutter starts and runs in the same zone.
Future<void> main() => http.runWithClient(_start, OfflineCachingClient.new);

Future<void> _start() async {
  WidgetsFlutterBinding.ensureInitialized();
  silenceLogsInRelease();
  installErrorSafetyNet();
  // Load the saved Font Size and Language first so the first screen
  // already uses them.
  final settings = await SettingsProvider.load();
  final localeProvider = await LocaleProvider.load();
  // New inbox items also show in the phone's notification bar while the
  // app is open or in the background (no Firebase needed).
  PhoneAlerts.instance.onTap = _openPhoneAlert;
  await PhoneAlerts.instance.start();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: localeProvider),
        ChangeNotifierProvider(create: (_) => UserProvider()),
        ChangeNotifierProvider(create: (_) => FarmerRegistrationProvider()),
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider(create: (_) => CartProvider()),
        ChangeNotifierProvider(create: (_) => OrderProvider()),
      ],
      child: const AgriGrowApp(),
    ),
  );
}

/// The app prints API responses and errors with debugPrint so they can be
/// read with `adb logcat` while developing. In the release app those lines
/// could show names, phone numbers and addresses to anyone with a USB cable,
/// so the release app prints nothing.
void silenceLogsInRelease() {
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }
}

/// Safety net for errors nobody caught.
/// - They are written to the log (debug builds) instead of disappearing.
/// - In the release app a broken part of a screen shows a small friendly
///   box instead of a blank grey area.
void installErrorSafetyNet() {
  // Errors thrown while building, laying out or painting a screen.
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('Uncaught Flutter error: ${details.exceptionAsString()}');
  };

  // Errors from async code (timers, futures) that no try/catch handled.
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('Uncaught error: $error\n$stack');
    return true; // handled: do not close the app
  };

  if (kReleaseMode) {
    ErrorWidget.builder = (FlutterErrorDetails details) => const FriendlyErrorBox();
  }
}

/// Shown in the release app in place of a part of the screen that failed
/// to draw. Uses plain grey so it fits on both farmer and buyer screens.
class FriendlyErrorBox extends StatelessWidget {
  const FriendlyErrorBox({super.key});

  static const String message =
      'Something went wrong on this part of the screen. Go back and try again.';

  @override
  Widget build(BuildContext context) {
    // The broken part may be very small or sit outside a MaterialApp, so
    // this box sets its own text direction and scrolls instead of overflowing.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        color: AppColors.pale(Color(0xFFF5F5F5)),
        alignment: Alignment.center,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(Icons.error_outline, color: Color(0xFF757575), size: 32),
              SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: Color(0xFF424242),
                  fontWeight: FontWeight.normal,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The app's Navigator, so screens can be opened from outside a page (the
/// Ratings Due screen when the server answers `403 ratings_pending`).
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// A tapped phone notification opens the inbox of the role logged in.
void _openPhoneAlert(String role) {
  final navigator = appNavigatorKey.currentState;
  final service = PhoneAlerts.currentService;
  if (navigator == null || service == null || service.role != role) return;
  final palette = switch (role) {
    NotificationService.roleBuyer => buyerNotificationPalette,
    NotificationService.roleMover => NotificationPalette.logistics,
    _ => NotificationPalette.farmer,
  };
  navigator.push(MaterialPageRoute<void>(
    builder: (_) => NotificationsScreen(canOpenAlerts: false, service: service, palette: palette),
  ));
}

class AgriGrowApp extends StatelessWidget {
  const AgriGrowApp({super.key});

  @override
  Widget build(BuildContext context) {
    final localeProvider = Provider.of<LocaleProvider>(context);

    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: 'FTH',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      locale: localeProvider.locale,
      supportedLocales: const [
        Locale('en'),
        Locale('fil'),
        Locale('pam'),
      ],
      localizationsDelegates: [
        const AppLocalizationsDelegate(),
        const FallbackMaterialLocalizationsDelegate(),
        const FallbackWidgetsLocalizationsDelegate(),
        const FallbackCupertinoLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // Font Size setting: multiplies the phone's own text size and applies
      // to every screen. Rebuilds right away when the setting changes.
      builder: (context, child) {
        final settingsProvider = Provider.of<SettingsProvider>(context);
        final mediaQuery = MediaQuery.of(context);
        return MediaQuery(
          data: mediaQuery.copyWith(
            textScaler: settingsProvider.textScalerFor(mediaQuery.textScaler),
          ),
          // The role's colours, for every page, sheet and dialog.
          child: Theme(
            data: AppTheme.forRole(Provider.of<UserProvider>(context).selectedRole),
            child: RatingsDueListener(
              navigatorKey: appNavigatorKey,
              child: OfflineBar(child: child ?? const SizedBox.shrink()),
            ),
          ),
        );
      },
      // Restores a saved login (stays logged in after closing the app/tab).
      home: const SessionGate(),
    );
  }
}

class FallbackMaterialLocalizationsDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const FallbackMaterialLocalizationsDelegate();
  @override
  bool isSupported(Locale locale) => locale.languageCode == 'pam';
  @override
  Future<MaterialLocalizations> load(Locale locale) => GlobalMaterialLocalizations.delegate.load(const Locale('fil'));
  @override
  bool shouldReload(FallbackMaterialLocalizationsDelegate old) => false;
}

class FallbackWidgetsLocalizationsDelegate extends LocalizationsDelegate<WidgetsLocalizations> {
  const FallbackWidgetsLocalizationsDelegate();
  @override
  bool isSupported(Locale locale) => locale.languageCode == 'pam';
  @override
  Future<WidgetsLocalizations> load(Locale locale) => GlobalWidgetsLocalizations.delegate.load(const Locale('fil'));
  @override
  bool shouldReload(FallbackWidgetsLocalizationsDelegate old) => false;
}

class FallbackCupertinoLocalizationsDelegate extends LocalizationsDelegate<CupertinoLocalizations> {
  const FallbackCupertinoLocalizationsDelegate();
  @override
  bool isSupported(Locale locale) => locale.languageCode == 'pam';
  @override
  Future<CupertinoLocalizations> load(Locale locale) => GlobalCupertinoLocalizations.delegate.load(const Locale('fil'));
  @override
  bool shouldReload(FallbackCupertinoLocalizationsDelegate old) => false;
}
