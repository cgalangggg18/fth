import 'dart:async';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/cart_provider.dart';
import '../../services/auth_service.dart';
import 'buyer_session.dart';
import 'cart_screen.dart';
import '../../localization/app_phrases.dart';
import '../../widgets/app_header.dart';

// The top bar shared by every bulk buyer tab (Browse, Farmers, Messages,
// Orders, Profile): one title size, one subtitle style and round cream
// buttons with orange icons, so the tabs look the same.

/// The buyer header as an [AppBar].
///
/// [subtitle] is a small grey line under [title] (e.g. the business name).
/// [titleWidget] replaces both (e.g. the Browse greeting).
/// [bottom] goes under the title row (e.g. the Browse search field).
/// [showBack] adds a back arrow, for screens opened on top of a tab (the
/// tabs themselves have none).
PreferredSizeWidget buyerAppBar({
  required String title,
  String? subtitle,
  Widget? titleWidget,
  List<Widget> actions = const [],
  PreferredSizeWidget? bottom,
  bool showBack = false,
  bool flat = false,
}) =>
    tabAppBar(
      title: title,
      subtitle: subtitle,
      titleWidget: titleWidget,
      bottom: bottom,
      showBack: showBack,
      flat: flat,
      actions: [
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          actions[i],
        ],
      ],
    );

/// A round button of the buyer header.
typedef BuyerHeaderButton = HeaderButton;

/// The cart button of the buyer header, with the number of cart lines.
class BuyerCartButton extends StatelessWidget {
  const BuyerCartButton({super.key});

  @override
  Widget build(BuildContext context) {
    final count = context.watch<CartProvider>().itemCount;
    return BuyerHeaderButton(
      icon: Icons.shopping_cart_outlined,
      tooltip: 'Cart',
      count: count,
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CartScreen())),
    );
  }
}

/// The Browse header greeting: the buyer's initial in a circle, then
/// "Good morning, Maria!" and today's date. It follows the phone's clock,
/// so the greeting and the date change by themselves (e.g. at noon or
/// after midnight) while the app stays open.
class BuyerGreeting extends StatefulWidget {
  /// Tapping the circle (e.g. opens the Profile tab).
  final VoidCallback? onAvatarTap;

  const BuyerGreeting({super.key, this.onAvatarTap});

  @override
  State<BuyerGreeting> createState() => _BuyerGreetingState();
}

class _BuyerGreetingState extends State<BuyerGreeting> {
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _scheduleNextMinute();
  }

  /// Wakes up at the start of each minute, and rebuilds only when the
  /// greeting or the date shown actually changes.
  void _scheduleNextMinute() {
    final now = DateTime.now();
    final nextMinute = DateTime(now.year, now.month, now.day, now.hour, now.minute + 1);
    _timer = Timer(nextMinute.difference(now), () {
      if (!mounted) return;
      final next = DateTime.now();
      if (_greetingFor(next) != _greetingFor(_now) || next.day != _now.day) {
        setState(() => _now = next);
      } else {
        _now = next;
      }
      _scheduleNextMinute();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static String _greetingFor(DateTime time) {
    if (time.hour < 12) return 'Good morning';
    if (time.hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  /// The contact person's first name, else the business name.
  static String _name() {
    final raw = AuthService.currentUserData ?? const <String, dynamic>{};
    final user = raw['user'] is Map ? raw['user'] as Map : raw;
    final first = (user['first_name'] ?? '').toString().trim();
    if (first.isNotEmpty) return first.split(RegExp(r'\s+')).first;
    return BuyerSession.businessName() ?? 'Buyer';
  }

  @override
  Widget build(BuildContext context) {
    final name = _name();
    final tone = RoleTone.current;
    return HeaderGreeting(
      line: '${context.tr(_greetingFor(_now))} · ${DateFormat('EEE, MMM d').format(_now)}',
      name: name,
      tone: tone,
      onTap: widget.onAvatarTap,
    );
  }
}
