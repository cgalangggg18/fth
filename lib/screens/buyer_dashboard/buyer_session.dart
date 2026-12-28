import 'package:flutter/material.dart';
import 'marketplace_widgets.dart' show BuyerColors;
import 'package:provider/provider.dart';
import '../../providers/cart_provider.dart';
import '../../providers/order_provider.dart';
import '../../providers/user_provider.dart';
import '../../services/auth_service.dart';
import '../../services/buyer_saved_farmers.dart';
import '../../services/buyer_saved_listings.dart';
import '../../services/crop_service.dart' show CropService;
import '../../services/notification_service.dart';
import '../../utils/delivery_estimate.dart' show SeenListings;
import '../authentication_screen.dart';
import '../language_selection_screen.dart';
import '../user_type_selection_screen.dart';
import 'buyer_messages.dart';
import 'harvest_alerts.dart';
import 'crop_watchlist.dart';
import '../../widgets/chat/farmer_auto_reply.dart';

/// Bulk buyer session helpers shared by the buyer screens.
class BuyerSession {
  BuyerSession._();

  /// Bottom-nav tab index the dashboard should switch to (Browse = 0,
  /// Farmers = 1, Messages = 2, Orders = 3, Profile = 4). The dashboard listens and
  /// resets it to null.
  static final ValueNotifier<int?> requestedTab = ValueNotifier<int?>(null);

  /// True asks the Farmers tab to show only the saved farmers (Profile >
  /// Saved farmers). The tab listens and resets it to false.
  static final ValueNotifier<bool> showSavedFarmers = ValueNotifier<bool>(false);

  static const int browseTab = 0;
  static const int farmersTab = 1;
  static const int messagesTab = 2;
  static const int ordersTab = 3;
  static const int profileTab = 4;

  /// Number of bottom-nav tabs.
  static const int tabCount = 5;

  /// Pops back to the dashboard and shows [tab].
  static void showDashboardTab(BuildContext context, int tab) {
    requestedTab.value = tab;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  static bool _loggingOut = false;

  /// True while [logout] runs (the server logout can take a few seconds).
  /// The dashboard ignores Android Back meanwhile.
  static bool get isLoggingOut => _loggingOut;

  /// Logs the buyer out: server logout, then clears the cart, orders, order
  /// notifications, messages, saved farmers and harvest alerts in memory,
  /// and any SnackBars, so the next account never sees them, and resets
  /// navigation to the app's home. With [openLogin] the bulk buyer login
  /// screen is opened on top of the normal Language -> Role stack, so its
  /// back arrow still works.
  ///
  /// The cart saved on the phone is deleted too, as the "Log out?" dialog
  /// says. With [keepSavedCart] (the session expired, the buyer didn't ask
  /// to leave) it stays under this account's id, so logging in again brings
  /// the cart back.
  static Future<void> logout(BuildContext context, {bool openLogin = false, bool keepSavedCart = false}) async {
    if (_loggingOut) return;
    _loggingOut = true;
    final cart = Provider.of<CartProvider>(context, listen: false);
    final orders = Provider.of<OrderProvider>(context, listen: false);
    final users = Provider.of<UserProvider>(context, listen: false);
    final navigator = Navigator.of(context, rootNavigator: true);
    final messenger = ScaffoldMessenger.maybeOf(context);

    try {
      await AuthService().logout();
    } finally {
      // SnackBars of this account ("New message from ...", order updates)
      // must not stay on the login screen, where their buttons would still
      // open this account's chats.
      messenger
        ?..clearSnackBars()
        ..removeCurrentSnackBar();
      cart.signOut(forgetSaved: !keepSavedCart);
      orders.clear();
      // Order notifications of this account (its own saved copy on the
      // phone is kept under its account id, so other accounts never see it).
      NotificationService.buyer.reset();
      // Messages of this account (list, unread count, photo links).
      BuyerMessagesController.instance.reset();
      // Saved farmers and watched crops stay stored under this account's id.
      SavedFarmers.instance.reset();
      SavedListings.instance.reset();
      CropWatchlist.instance.reset();
      FarmerAutoReply.reset();
      CropService.hiddenFarmerIds = null;
      CropService.knownFarmerNames = null;
      HarvestAlerts.instance.reset();
      // Listings remembered for this account's orders.
      SeenListings.clear();
      requestedTab.value = null;
      showSavedFarmers.value = false;
      _loggingOut = false;
    }

    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LanguageSelectionScreen()),
      (route) => false,
    );
    if (openLogin) {
      users.setRole(UserRole.bulkBuyer);
      navigator.push(MaterialPageRoute(builder: (_) => const UserTypeSelectionScreen()));
      // The named login route, so a sign-up or account check started from
      // it comes back to this login (and Back from it to the role screen).
      navigator.push(AuthenticationScreen.route());
    }
  }

  /// Asks for confirmation, then [logout].
  static Future<void> confirmLogout(BuildContext context) async {
    final cart = Provider.of<CartProvider>(context, listen: false);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        content: Text(
          cart.itemCount > 0
              ? 'Your cart (${cart.itemCount} ${cart.itemCount == 1 ? 'item' : 'items'}) will be cleared.'
              : 'You will need to log in again to see listings and orders.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: BuyerColors.orange, foregroundColor: BuyerColors.onOrange),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await logout(context);
  }

  /// Tells the buyer the session is over and offers to log in again.
  /// [message] is the server's text when it sent one.
  static Future<void> showSessionExpired(BuildContext context, {String? message}) async {
    final relogin = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Please log in again'),
        content: Text(
          (message != null && message.trim().isNotEmpty)
              ? message
              : 'Your session has expired. Please log in again.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: BuyerColors.orange, foregroundColor: BuyerColors.onOrange),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log in again'),
          ),
        ],
      ),
    );
    if (relogin != true || !context.mounted) return;
    await logout(context, openLogin: true, keepSavedCart: true);
  }

  /// Name shown for the logged-in business, or null when unknown.
  static String? businessName() {
    final user = AuthService.currentUserData;
    if (user == null) return null;
    for (final key in const ['business_name', 'company_name', 'name', 'full_name']) {
      final v = user[key];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    // GET /api/businesses/me/ sends it as organization.business_name.
    for (final key in const ['organization', 'business']) {
      final business = user[key];
      if (business is Map) {
        final v = business['business_name'] ?? business['name'];
        if (v is String && v.trim().isNotEmpty) return v.trim();
      }
    }
    final first = user['first_name'], last = user['last_name'];
    final joined = '${first is String ? first : ''} ${last is String ? last : ''}'.trim();
    return joined.isEmpty ? null : joined;
  }

  /// Secondary account line (email / username), or null.
  static String? accountLine() {
    final user = AuthService.currentUserData;
    if (user == null) return null;
    for (final key in const ['email', 'username', 'phone_number']) {
      final v = user[key];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }
}
