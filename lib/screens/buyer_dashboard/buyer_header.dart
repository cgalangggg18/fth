import 'dart:async';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/cart_provider.dart';
import '../../services/auth_service.dart';
import 'buyer_session.dart';
import 'cart_screen.dart';
import 'marketplace_widgets.dart' show BuyerColors;
import '../../localization/app_phrases.dart';

// The top bar shared by every bulk buyer tab (Browse, Farmers, Messages,
// Orders, Profile): one title size, one subtitle style and round cream
// buttons with orange icons, so the tabs look the same.

/// Height of the header without a subtitle.
const double _headerHeight = 64;

/// Height of the header with a subtitle under the title.
const double _headerHeightWithSubtitle = 72;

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
}) {
  final sub = subtitle?.trim() ?? '';
  final hasSubtitle = sub.isNotEmpty;
  return AppBar(
    backgroundColor: AppColors.surface,
    surfaceTintColor: AppColors.surface,
    elevation: 0,
    scrolledUnderElevation: 0,
    automaticallyImplyLeading: false,
    leading: showBack ? BackButton(color: AppColors.text) : null,
    toolbarHeight: (hasSubtitle || titleWidget != null) ? _headerHeightWithSubtitle : _headerHeight,
    titleSpacing: showBack ? 0 : 16,
    shape: Border(bottom: BorderSide(color: Colors.grey.shade200)),
    title: titleWidget ?? Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        TrText(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.text,
            fontWeight: FontWeight.w800,
            fontSize: 22,
            letterSpacing: -0.3,
          ),
        ),
        if (hasSubtitle) ...[
          const SizedBox(height: 2),
          TrText(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.ink(Colors.grey.shade600),
              fontSize: 12,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ],
    ),
    actions: [
      for (var i = 0; i < actions.length; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        actions[i],
      ],
      const SizedBox(width: 12),
    ],
    bottom: bottom,
  );
}

/// A round cream button with an orange icon and an optional red count, for
/// the buyer header.
class BuyerHeaderButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Shown as a small red count on the button when above 0.
  final int count;

  const BuyerHeaderButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.count = 0,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final label = count > 0 ? '$tooltip ($count)' : tooltip;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        // 48 px: the size a thumb hits easily.
        child: SizedBox(
          width: 48,
          height: 48,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Material(
                color: AppColors.pale(BuyerColors.cream),
                shape: const CircleBorder(side: BorderSide(color: BuyerColors.creamBorder)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onPressed,
                  child: Center(
                    child: Icon(
                      icon,
                      size: 21,
                      color: enabled ? BuyerColors.orange : BuyerColors.orange.withValues(alpha: 0.4),
                    ),
                  ),
                ),
              ),
              if (count > 0)
                Positioned(
                  top: -3,
                  right: -3,
                  child: IgnorePointer(
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: Colors.red,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      alignment: Alignment.center,
                      child: TrText(
                        count > 99 ? '99+' : '$count',
                        // Never scaled, so it always fits on the button.
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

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
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();

    return Row(
      children: [
        Semantics(
          button: widget.onAvatarTap != null,
          label: 'Profile',
          excludeSemantics: true,
          child: GestureDetector(
            onTap: widget.onAvatarTap,
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: AppColors.pale(BuyerColors.cream),
                shape: BoxShape.circle,
                border: Border.all(color: BuyerColors.orange, width: 2),
              ),
              alignment: Alignment.center,
              child: TrText(
                initial,
                // Never scaled: the letter must stay inside the circle.
                textScaler: TextScaler.noScaling,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFFE65100)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Greeting and date on a small line, the name on its own line,
              // so the name always shows (Filipino greetings are longer).
              Text(
                '${context.tr(_greetingFor(_now))} · ${DateFormat('EEE, MMM d').format(_now)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.grey.shade700), fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 1),
              // A very long name shrinks to fit instead of being cut off.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '$name!',
                  maxLines: 1,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.text),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
