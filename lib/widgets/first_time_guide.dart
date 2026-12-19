import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:farmm/theme/app_theme.dart';
import '../localization/app_phrases.dart';
import '../services/auth_service.dart';

/// Whose guide to show; each role has its own cards and colours.
enum GuideRole { farmer, buyer, logistics }

class _GuidePage {
  final IconData icon;
  final String title;
  final String text;
  const _GuidePage(this.icon, this.title, this.text);
}

/// A few short cards that explain the app the first time someone opens
/// their Home, in their role's colours. Skip closes it. It shows once per
/// account on this phone, and can be shown again from Help.
class FirstTimeGuide {
  FirstTimeGuide._();

  static const String _seenPrefix = 'guide_seen:';

  static const Map<GuideRole, List<_GuidePage>> _pages = {
    GuideRole.farmer: [
      _GuidePage(Icons.agriculture_rounded, 'Welcome to AniHatid',
          'Sell your harvest to bulk buyers. A delivery company carries it from your farm to the buyer.'),
      _GuidePage(Icons.home_rounded, 'Home',
          '"Needs attention" at the top shows what is waiting for you. Tap its button to go straight there.'),
      _GuidePage(Icons.eco_rounded, 'Crops',
          'Add your crops with their harvest dates and price, so buyers can see them and order.'),
      _GuidePage(Icons.receipt_long_rounded, 'Orders',
          'Accept or decline what buyers order. When you accept, choose the delivery date.'),
      _GuidePage(Icons.chat_rounded, 'Messages and help',
          'Chat with buyers and delivery companies. If you get stuck, open Profile, then Help.'),
    ],
    GuideRole.buyer: [
      _GuidePage(Icons.storefront_rounded, 'Welcome to AniHatid',
          'Buy crops in bulk straight from local farmers. A delivery company brings them to your business.'),
      _GuidePage(Icons.search_rounded, 'Browse',
          'Tap a crop to see its price, harvest date and farmer. Add it to your cart, then place your order.'),
      _GuidePage(Icons.local_shipping_rounded, 'Orders',
          'Follow each order: the farmer\'s answer, the delivery company, and when it arrives.'),
      _GuidePage(Icons.payments_rounded, 'Paying',
          'When your order arrives, pay with GCash in the app within 24 hours of arrival.'),
      _GuidePage(Icons.chat_rounded, 'Messages and help',
          'Chat with farmers and delivery companies. If you get stuck, open Profile, then Help.'),
    ],
    GuideRole.logistics: [
      _GuidePage(Icons.local_shipping_rounded, 'Welcome to AniHatid',
          'Carry farmers\' crops to bulk buyers. Your company is paid for each delivery.'),
      _GuidePage(Icons.inventory_2_rounded, 'Deliveries',
          'Open deliveries are accepted orders no company has taken yet. Choose the ones you can carry.'),
      _GuidePage(Icons.route_rounded, 'Trips',
          'Tick the deliveries waiting for a trip and plan one with a driver and a vehicle.'),
      _GuidePage(Icons.photo_camera_rounded, 'Pickup and arrival',
          'Tap "Picked up at the farm" at the farm. At the buyer, tap "Arrived" and take a photo so the buyer can pay.'),
      _GuidePage(Icons.chat_rounded, 'Messages and help',
          'Chat with farmers and buyers about pickup and drop-off. If you get stuck, open Profile, then Help.'),
    ],
  };

  static ({Color dark, Color light}) colorsOf(GuideRole role) => switch (role) {
        GuideRole.farmer => (dark: const Color(0xFF2E7D32), light: const Color(0xFFE8F5E9)),
        GuideRole.buyer => (dark: const Color(0xFFF57C00), light: const Color(0xFFFFF5E6)),
        GuideRole.logistics => (dark: const Color(0xFF0277BD), light: const Color(0xFFE1F5FE)),
      };

  static String _key(GuideRole role) {
    final user = AuthService.currentUserData;
    final id = (user?['user_id'] ?? user?['id'])?.toString() ?? '';
    return '$_seenPrefix${role.name}:$id';
  }

  /// Shows the guide unless this account already saw it on this phone.
  static Future<void> showIfNew(BuildContext context, GuideRole role) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_key(role)) ?? false) return;
    if (!context.mounted) return;
    // Marked first, so it never comes back even if the app closes midway.
    await prefs.setBool(_key(role), true);
    if (!context.mounted) return;
    await show(context, role);
  }

  /// Always shows the guide (the "Show the guide again" button in Help).
  static Future<void> show(BuildContext context, GuideRole role) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _GuideDialog(pages: _pages[role]!, colors: colorsOf(role)),
    );
  }
}

class _GuideDialog extends StatefulWidget {
  final List<_GuidePage> pages;
  final ({Color dark, Color light}) colors;

  const _GuideDialog({required this.pages, required this.colors});

  @override
  State<_GuideDialog> createState() => _GuideDialogState();
}

class _GuideDialogState extends State<_GuideDialog> {
  final PageController _controller = PageController();
  int _page = 0;

  bool get _last => _page == widget.pages.length - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_last) {
      Navigator.pop(context);
    } else {
      _controller.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.colors.dark;
    final light = widget.colors.light;
    final height = MediaQuery.sizeOf(context).height;
    return Dialog(
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height * 0.8, maxWidth: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                  child: TrText('Skip', style: TextStyle(color: AppColors.textMuted, fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
            Flexible(
              child: PageView.builder(
                controller: _controller,
                itemCount: widget.pages.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, i) {
                  final page = widget.pages[i];
                  // Scrolls when the text is large, instead of overflowing.
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
                    child: Column(
                      children: [
                        Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(color: light, shape: BoxShape.circle),
                          child: Icon(page.icon, size: 48, color: dark),
                        ),
                        const SizedBox(height: 20),
                        TrText(
                          page.title,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: dark),
                        ),
                        const SizedBox(height: 12),
                        TrText(
                          page.text,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 17, height: 1.4, color: AppColors.text),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            // Which card this is.
            Semantics(
              label: context.trf('Card {n} of {total}', {'n': _page + 1, 'total': widget.pages.length}),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int i = 0; i < widget.pages.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _page ? 22 : 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: i == _page ? dark : dark.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _next,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: dark,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(54),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: TrText(
                    _last ? 'Start using AniHatid' : 'Next',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
