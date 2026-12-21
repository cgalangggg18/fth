import 'dart:async';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/conversation_models.dart';
import '../../services/auth_service.dart';
import '../../services/conversation_inbox.dart';
import '../../services/conversation_service.dart';
import '../../services/logistics_service.dart';
import '../../widgets/chat/chat_widgets.dart';
import '../../widgets/chat/conversation_view.dart';
import '../../widgets/notification_bell_button.dart';
import '../../services/notification_service.dart';
import '../language_selection_screen.dart';
import '../../localization/app_phrases.dart';

// Shared pieces of the logistics dashboard: the light-blue theme, the data
// the tabs show (one controller), opening a chat, and logging out.

class LogisticsColors {
  LogisticsColors._();

  /// The logistics colour of the sign-up and login screens (#03A9F4).
  static const Color primary = Color(0xFF03A9F4);

  /// Darker blue for text and selected items.
  static const Color dark = Color(0xFF0277BD);

  /// Light blue backgrounds.
  static const Color light = Color(0xFFE1F5FE);
  static const Color border = Color(0xFFB3E5FC);
  static const Color background = Color(0xFFF5FAFD);
}

const ChatPalette logisticsChatPalette = ChatPalette(
  accent: LogisticsColors.dark,
  mine: LogisticsColors.dark,
  theirs: LogisticsColors.light,
  border: LogisticsColors.border,
  badge: LogisticsColors.primary,
);

final NumberFormat _kgFormat = NumberFormat('#,##0.##');

String formatKg(double? kg) => kg == null ? '— kg' : '${_kgFormat.format(kg)} kg';

final NumberFormat _pesoFormat = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);

String formatPeso(double amount) => _pesoFormat.format(amount);

String formatDay(DateTime? day) => day == null ? 'No date set' : DateFormat('EEE, MMM d, y').format(day);

String formatDateTime(DateTime? time) => time == null ? 'No ETA set' : DateFormat('MMM d, h:mm a').format(time);

/// The logged-in manager's user id (for "my" chat bubbles).
String? logisticsAccountId() {
  final id = AuthService.currentUserData?['user_id'] ?? AuthService.currentUserData?['id'];
  final text = id?.toString().trim();
  return (text == null || text.isEmpty) ? null : text;
}

/// The company name from GET /api/movers/me/ ("organization").
String? logisticsCompanyName() {
  final org = AuthService.currentUserData?['organization'];
  if (org is Map) {
    // mover_name is the v3 key; business_name the old one.
    final name = (org['mover_name'] ?? org['business_name'])?.toString().trim();
    if (name != null && name.isNotEmpty) return name;
  }
  return null;
}

/// White header with a title, an optional grey line and blue icon buttons.
PreferredSizeWidget logisticsAppBar({required String title, String? subtitle, List<Widget> actions = const []}) {
  final sub = subtitle?.trim() ?? '';
  return AppBar(
    backgroundColor: AppColors.surface,
    surfaceTintColor: AppColors.surface,
    elevation: 0,
    scrolledUnderElevation: 0,
    automaticallyImplyLeading: false,
    toolbarHeight: sub.isEmpty ? 64 : 72,
    titleSpacing: 16,
    shape: Border(bottom: BorderSide(color: Colors.grey.shade200)),
    title: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        TrText(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w800, fontSize: 22),
        ),
        if (sub.isNotEmpty) ...[
          const SizedBox(height: 2),
          TrText(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12, fontWeight: FontWeight.w500),
          ),
        ],
      ],
    ),
    actions: [
      ...actions,
      NotificationBellButton(service: NotificationService.mover, palette: NotificationPalette.logistics),
      const SizedBox(width: 8),
    ],
  );
}

/// Round light-blue icon button for the logistics headers.
class LogisticsHeaderButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const LogisticsHeaderButton({super.key, required this.icon, required this.tooltip, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: AppColors.pale(LogisticsColors.light),
          shape: const CircleBorder(side: BorderSide(color: LogisticsColors.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            // 48 px: the size a thumb hits easily.
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(icon, size: 22, color: onPressed == null ? Colors.grey : LogisticsColors.dark),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small coloured label, e.g. a trip or order status.
class StatusChip extends StatelessWidget {
  final String label;
  final Color color;
  final Color background;

  const StatusChip({super.key, required this.label, required this.color, required this.background});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(20)),
      child: TrText(
        context.tr(label).toUpperCase(),
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.4),
      ),
    );
  }
}

/// A grey line with an icon in front.
class IconLine extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool muted;

  const IconLine({super.key, required this.icon, required this.text, this.muted = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: muted ? Colors.grey.shade400 : LogisticsColors.dark),
          const SizedBox(width: 6),
          Expanded(
            child: TrText(
              text,
              style: TextStyle(
                fontSize: 13,
                color: muted ? Colors.grey.shade500 : AppColors.text,
                fontStyle: muted ? FontStyle.italic : FontStyle.normal,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Centered message with an icon, for empty lists and errors.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: AppColors.pale(LogisticsColors.light), shape: BoxShape.circle),
            child: Icon(icon, size: 40, color: LogisticsColors.dark),
          ),
          const SizedBox(height: 14),
          TrText(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          TrText(message, textAlign: TextAlign.center, style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 13.5)),
          if (action != null) ...[const SizedBox(height: 14), action!],
        ],
      ),
    );
  }
}

// --- Data -------------------------------------------------------------------

/// Deliveries, trips and vehicles of the logged-in company, loaded together
/// so every tab agrees (e.g. which vehicle is busy, which order is on which
/// trip).
class LogisticsController extends ChangeNotifier {
  LogisticsController._();
  static final LogisticsController instance = LogisticsController._();

  final LogisticsService _service = LogisticsService.instance;

  /// This company's deliveries: v3 Deliveries it chose, and old orders whose
  /// buyers chose it.
  List<LogisticsDelivery> deliveries = const [];
  List<LogisticsTrip> trips = const [];
  List<LogisticsVehicle> vehicles = const [];
  List<LogisticsDriver> drivers = const [];

  /// v3 Deliveries no company has chosen yet.
  List<OpenDelivery> openDeliveries = const [];

  /// Server-side Open Delivery filters (see [JobFilters.serverQuery]).
  String openQuery = '';

  /// Consolidation Groups among them (Ready Loads), suggested by the server.
  List<ConsolidationGroup> groups = const [];

  bool loading = false;
  bool hasLoaded = false;
  String? error;

  Future<void>? _inFlight;
  int _generation = 0;

  Future<void> refresh() {
    final running = _inFlight;
    if (running != null) return running;
    final future = _load();
    _inFlight = future;
    future.whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    }).ignore();
    return future;
  }

  Future<void> _load() async {
    final generation = _generation;
    loading = true;
    notifyListeners();
    // The inbox loads alongside (its own errors show in its list).
    unawaited(NotificationService.mover.syncServer());
    final (d, c, o, t, v, dr, g) = await (
      _service.fetchDeliveries(),
      _service.fetchChosenDeliveries(),
      _service.fetchOpenDeliveries(query: openQuery),
      _service.fetchTrips(),
      _service.fetchVehicles(),
      _service.fetchDrivers(),
      _service.fetchGroups(),
    ).wait;
    if (generation != _generation) return;
    if (d.success || c.success) {
      // Keep the half that failed as it was.
      final old = d.success ? d.data! : deliveries.where((x) => !x.isV3).toList();
      final chosen = c.success ? c.data! : deliveries.where((x) => x.isV3).toList();
      deliveries = [...chosen, ...old];
    }
    if (o.success) openDeliveries = o.data!;
    // Groups are a suggestion: a failure only hides them.
    groups = g.success ? g.data! : const [];
    if (t.success) trips = t.data!;
    if (v.success) vehicles = v.data!;
    if (dr.success) drivers = dr.data!;
    final failed = <LogisticsResult<Object?>>[d, c, o, t, v, dr].where((r) => !r.success).toList();
    error = failed.isEmpty ? null : failed.first.message;
    if (failed.any((r) => r.authExpired)) AuthService.sessionExpired.value = true;
    loading = false;
    hasLoaded = true;
    notifyListeners();
  }

  void reset() {
    _generation++;
    _inFlight = null;
    deliveries = const [];
    trips = const [];
    vehicles = const [];
    drivers = const [];
    openDeliveries = const [];
    groups = const [];
    openQuery = '';
    loading = false;
    hasLoaded = false;
    error = null;
    notifyListeners();
  }

  LogisticsVehicle? vehicleById(int? id) {
    for (final v in vehicles) {
      if (v.id == id) return v;
    }
    return null;
  }

  LogisticsDelivery? deliveryById(int id) {
    for (final d in deliveries) {
      if (d.orderId == id) return d;
    }
    return null;
  }

  /// The planned or ongoing trip of [driverId], or null.
  LogisticsTrip? activeTripOfDriver(int driverId) {
    for (final t in trips) {
      if (t.isActive && t.driverId == driverId) return t;
    }
    return null;
  }

  /// The planned or ongoing trip of [vehicleId], or null.
  LogisticsTrip? activeTripOf(int vehicleId) {
    for (final t in trips) {
      if (t.isActive && t.vehicleId == vehicleId) return t;
    }
    return null;
  }

  List<LogisticsDelivery> get waiting => deliveries.where((d) => d.isWaiting).toList();
  List<LogisticsDelivery> get onTrip =>
      deliveries.where((d) => !d.isDelivered && (d.tripId != null || d.status == 'picked_up')).toList();
  List<LogisticsDelivery> get delivered => deliveries.where((d) => d.isDelivered).toList();
}

/// The logistics manager's chats with farmers and buyers.
class LogisticsMessagesController extends ConversationInbox {
  LogisticsMessagesController._() : super(ConversationService.logistics);
  static final LogisticsMessagesController instance = LogisticsMessagesController._();
}

// --- Chat -------------------------------------------------------------------

String roleWord(ChatParticipant participant) => switch (participant.role) {
      'Farmer' => 'farmer',
      'Bulk_Buyer' => 'buyer',
      'Logistics_Manager' || 'Mover_Manager' => 'logistics',
      _ => 'user',
    };

class LogisticsChatScreen extends StatelessWidget {
  final ChatConversation conversation;

  const LogisticsChatScreen({super.key, required this.conversation});

  /// The farmer's or buyer's profile: the deliveries this company has
  /// with them.
  static void _showProfile(BuildContext context, ChatParticipant participant) {
    final id = participant.userId;
    String status(String s) => s.isEmpty ? s : (s[0].toUpperCase() + s.substring(1)).replaceAll('_', ' ');
    showChatProfileSheet(
      context,
      participant: participant,
      orders: [
        for (final d in LogisticsController.instance.deliveries)
          if (id != null && (d.farmerId == id || d.buyerId == id))
            ChatProfileOrder(
              ['${context.tr('Order')} #${d.orderId}', ?d.cropName].join(' • '),
              status(d.status),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final participant = conversation.participant;
    return ConversationView(
      service: ConversationService.logistics,
      conversation: conversation,
      myUserId: logisticsAccountId(),
      palette: logisticsChatPalette,
      inbox: LogisticsMessagesController.instance,
      otherWord: roleWord(participant),
      emptyHint: 'Say hello to ${participant.name}. You can agree on pickup times, directions or delivery details.',
      onNeedsLogin: (_) => AuthService.sessionExpired.value = true,
      headerBuilder: (context, conversation) => Row(
        children: [
          ChatRoleAvatar(participant: conversation.participant, size: 40),
          const SizedBox(width: 10),
          Expanded(
            child: ChatParticipantTitle(
              participant: conversation.participant,
              linkColor: LogisticsColors.dark,
              onViewProfile: () => _showProfile(context, conversation.participant),
            ),
          ),
        ],
      ),
    );
  }

}

/// Opens (or starts) the chat with the farmer or buyer [userId].
Future<void> openLogisticsChat(BuildContext context, String? userId, {required String who}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  if (userId == null || userId.isEmpty) {
    messenger.showSnackBar(SnackBar(content: TrText('This $who can\'t receive messages.')));
    return;
  }
  try {
    final conversation = await ConversationService.logistics.startConversation(userId);
    unawaited(LogisticsMessagesController.instance.refresh());
    await navigator.push(MaterialPageRoute(builder: (_) => LogisticsChatScreen(conversation: conversation)));
  } on ConversationException catch (e) {
    messenger.showSnackBar(SnackBar(content: TrText('Couldn\'t open the chat: ${e.message}')));
  }
}

// --- Session ----------------------------------------------------------------

bool _loggingOut = false;

/// Logs out on the server, forgets this company's data and goes back to the
/// start of the app.
Future<void> logoutLogistics(BuildContext context) async {
  if (_loggingOut) return;
  _loggingOut = true;
  final navigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await AuthService().logout();
  } finally {
    messenger?.clearSnackBars();
    LogisticsController.instance.reset();
    NotificationService.mover.reset();
    LogisticsMessagesController.instance.reset();
    _loggingOut = false;
  }
  navigator.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const LanguageSelectionScreen()),
    (route) => false,
  );
}

Future<void> confirmLogoutLogistics(BuildContext context) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const TrText('Log out?'),
      content: const TrText('You will need to log in again to see your deliveries and trips.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: LogisticsColors.dark, foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(ctx, true),
          child: const TrText('Log out'),
        ),
      ],
    ),
  );
  if (yes == true && context.mounted) await logoutLogistics(context);
}
