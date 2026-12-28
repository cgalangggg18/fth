import 'package:flutter/material.dart';
import '../screens/photo_credits_screen.dart';
import 'package:farmm/theme/app_theme.dart';
import '../localization/app_phrases.dart';
import 'first_time_guide.dart';
import '../widgets/app_header.dart';
export 'first_time_guide.dart' show GuideRole, FirstTimeGuide;

/// One help page: a title and a few short steps in plain words.
class HelpTopic {
  final String title;
  final List<String> steps;

  const HelpTopic({required this.title, required this.steps});
}

/// The help text for every topic. To add a new topic, add one entry here
/// and call `showHelpSheet(context, topic: 'your_key')`.
const Map<String, HelpTopic> helpTopics = {
  'login': HelpTopic(
    title: 'Help with logging in',
    steps: [
      'Type the username and password you chose when you signed up.',
      'Tap the eye icon to see your password and check that it is typed correctly.',
      'Capital and small letters are different. Check that Caps Lock is off.',
      'The first login of the day can take up to one minute. Please wait and do not close the app.',
      'No account yet? Tap "Sign Up" below the Login button.',
    ],
  ),
  'signup': HelpTopic(
    title: 'Help with signing up',
    steps: [
      'Fill in every box. Boxes marked with * are required.',
      'Use your real name, the same as on your valid ID.',
      'Choose your address from the lists: province first, then city or town, then barangay.',
      'If an address list is empty, check your internet and tap "Try again".',
      'Farm size is in hectares. One hectare is 10,000 square meters. You can type a number like 2.5.',
      'Tap the back arrow at any time to go back one step. Your answers are kept.',
    ],
  ),
  'documents': HelpTopic(
    title: 'Help with document photos',
    steps: [
      'Tap a document box to open the camera, then take a clear photo.',
      'A valid ID is a government ID with your photo, such as a National ID, driver\'s license or voter\'s ID.',
      'A utility bill is a recent electricity or water bill that shows your name and address.',
      'Put the paper on a flat table in a bright place. Avoid shadows and glare.',
      'All four corners of the paper must be inside the photo, and the words must be easy to read.',
      'Not happy with a photo? You can take it again. Tap the small round arrow on the photo, or tap the photo.',
    ],
  ),
  'verification': HelpTopic(
    title: 'Help with the verification code',
    steps: [
      'After you sign up, the FTH team checks your details and documents.',
      'A letter with your code is then sent to the address you gave. This usually takes 5 to 7 days.',
      'The code has 8 characters. Type it exactly as printed on the letter.',
      'You do not need to stay on this screen. You can close the app and come back when the letter arrives.',
      'If the code is not accepted, check each letter and number and try again.',
    ],
  ),
  'farmer_dashboard': HelpTopic(
    title: 'Help for farmers',
    steps: [
      'Home shows your orders, sales and reminders.',
      'Crops is where you add a crop, update its growth stage and set its price.',
      'Orders shows what buyers ordered. Open an order to accept it or update it.',
      'Profile has your account, your farms, and Settings for language and text size.',
      'Pull the screen down to load the newest information.',
    ],
  ),
  'buyer_dashboard': HelpTopic(
    title: 'Help for buyers',
    steps: [
      'Browse the crops and tap one to see its price, harvest date and farmer.',
      'Tap "Add to cart", choose how many kilos, then open the cart to place your order.',
      'A "Pre-order" crop is not yet harvested. It is delivered after the harvest date.',
      'Orders shows the status of everything you ordered.',
      'Pull the screen down to load the newest information.',
    ],
  ),
  'logistics_dashboard': HelpTopic(
    title: 'Help for logistics',
    steps: [
      'Open deliveries are orders a farmer accepted that no company has taken yet. Tap "Choose this delivery" to carry one.',
      'Tick the deliveries waiting for a trip, tap "Plan a trip", choose a driver and a vehicle and, if you like, an arrival time.',
      'At the farm, tap "Picked up at the farm". At the buyer, tap "Arrived at the buyer" and take a photo; the buyer then pays in the app.',
      'New trips move by themselves: In transit after the first pickup, Completed when every delivery has arrived.',
      'You can give a delivery back for free until the day before its pickup date. Later than that adds a Violation to your company.',
      'Vehicles: add your trucks with their maximum load in kg, and your drivers. Every trip needs a driver.',
      'Use the Farmer and Buyer buttons on a delivery to chat about pickup or drop-off.',
      'Pull the screen down to load the newest information.',
    ],
  ),
  'general': HelpTopic(
    title: 'Help',
    steps: [
      'FTH connects farmers, bulk buyers and logistics companies.',
      'The app needs an internet connection. The first screen can take up to one minute to load.',
      'If something does not load, check your internet, then go back and try again.',
      'You can change the language and the text size in Profile.',
    ],
  ),
};

/// Shown as the last line of every help page. No phone number, email or
/// link is given here on purpose.
const String helpContactLine = 'For anything else, contact the FTH team.';

/// Opens a scrollable bottom sheet with short, plain-language steps.
///
/// [topic] is one of the keys of [helpTopics] ('login', 'signup',
/// 'documents', 'verification', 'farmer_dashboard', 'buyer_dashboard',
/// 'general'). An unknown topic shows the 'general' page.
/// Set [forBuyer] to use the buyer orange instead of the farmer green, or
/// [forLogistics] for the logistics blue.
Future<void> showHelpSheet(
  BuildContext context, {
  required String topic,
  bool forBuyer = false,
  bool forLogistics = false,
}) {
  final help = helpTopics[topic] ?? helpTopics['general']!;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => _HelpSheet(help: help, forBuyer: forBuyer, forLogistics: forLogistics),
  );
}

class _HelpSheet extends StatelessWidget {
  final HelpTopic help;
  final bool forBuyer;

  final bool forLogistics;

  const _HelpSheet({required this.help, required this.forBuyer, this.forLogistics = false});

  // Same colours as the rest of the app: farmer green or buyer orange.
  Color get _dark => forLogistics
      ? const Color(0xFF0277BD)
      : (forBuyer ? const Color(0xFF8A3400) : const Color(0xFF2E7D32));
  Color get _lightBg => forLogistics
      ? const Color(0xFFE1F5FE)
      : (forBuyer ? const Color(0xFFFFF5E6) : const Color(0xFFE8F5E9));

  @override
  Widget build(BuildContext context) {
    // The sheet is never taller than 85% of the screen; the steps scroll.
    final maxHeight = MediaQuery.of(context).size.height * 0.85;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Title row with a close button.
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Icon(Icons.help_outline, color: _dark, size: 26),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: TrText(
                        help.title,
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: _dark),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // The steps. Flexible + scroll view keeps large text from overflowing.
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (int i = 0; i < help.steps.length; i++) _buildStep(i + 1, help.steps[i]),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.pale(_lightBg),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: TrText(
                        helpContactLine,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.text),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _dark,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => Navigator.pop(context),
                child: const TrText('OK, got it', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// One numbered step: a small number circle and the text beside it.
  Widget _buildStep(int number, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.pale(_lightBg), shape: BoxShape.circle),
            // The number keeps its size so it always fits inside the circle.
            child: TrText(
              '$number',
              textScaler: TextScaler.noScaling,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _dark),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: TrText(
                text,
                style: TextStyle(fontSize: 16, height: 1.4, color: AppColors.text),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// --- Help screen: "How do I…?" per role ------------------------------------

/// The questions on each role's Help screen. Each answer is a few short
/// steps; tap a question to open it.
const Map<GuideRole, List<HelpTopic>> helpQuestions = {
  GuideRole.farmer: [
    HelpTopic(title: 'How do I answer an order?', steps: [
      'Open Orders. New orders that need your answer are under "New".',
      'Check the crop, the kilos and the buyer on the order card.',
      'Tap Accept and choose the delivery date. For a pre-order you can only choose a day within the harvest days.',
      'Or tap Decline and choose a reason. The buyer is told right away.',
      'An order nobody answers is cancelled after a while, so answer soon.',
    ]),
    HelpTopic(title: 'How do I put a crop up for buyers?', steps: [
      'Open Crops and add your crop.',
      'Set its harvest dates, so buyers see whether it is Ready or still Growing.',
      'Set the price per kilo and how many kilos you can sell, then publish it so buyers can see it.',
      'Keep the stock up to date. Buyers can\'t order a crop that is sold out.',
    ]),
    HelpTopic(title: 'How does delivery work?', steps: [
      'After you accept, a delivery company chooses the order. Its name shows on the order card.',
      'The company picks up the crop at your farm and brings it to the buyer on the delivery date.',
      'Open the order to see its history: accepted, delivery company chosen, picked up, arrived.',
    ]),
    HelpTopic(title: 'When do I get paid?', steps: [
      'The buyer pays with GCash in the app after the order arrives.',
      'Your share then shows in Profile, under "Payouts & GCash number". The Payouts card on Home shows what is on its way.',
      'Set your GCash number there, so the money reaches you.',
    ]),
    HelpTopic(title: 'How do I find an old order?', steps: [
      'Open Orders and type in the search box: an order number, a crop or the buyer\'s name.',
      'Tap the calendar button to show only orders placed on some days. Tap the x on the dates to show all again.',
    ]),
    HelpTopic(title: 'How do I chat with a buyer or a delivery company?', steps: [
      'Open Messages, or tap "Message buyer" on an order card.',
      'Tap the name at the top of a chat to see the person\'s profile.',
      'The colour tells you who they are: green for farmers, orange for buyers, blue for delivery companies.',
    ]),
  ],
  GuideRole.buyer: [
    HelpTopic(title: 'How do I order a crop?', steps: [
      'Open Browse and tap a crop to see its price, harvest date and farmer.',
      'Tap "Add to cart" and choose how many kilos.',
      'Open the cart, check the delivery fee and place your order.',
      'The farmer then accepts or declines. You get a notification either way.',
    ]),
    HelpTopic(title: 'What is a pre-order?', steps: [
      'A pre-order is for a crop that is not harvested yet.',
      'When the farmer accepts, they choose a delivery date within the harvest days.',
    ]),
    HelpTopic(title: 'How does delivery work?', steps: [
      'After the farmer accepts, a delivery company chooses your order. Its name shows on the order.',
      'If no company chooses it, you can keep waiting or cancel for free.',
      'The company brings the crop to your business address on the delivery date.',
    ]),
    HelpTopic(title: 'How do I pay?', steps: [
      'When your order arrives, the driver takes a photo. You can see it on the order.',
      'Tap Pay on the order and pay with GCash.',
      'Pay within 24 hours of arrival to avoid a Violation.',
    ]),
    HelpTopic(title: 'What is a Violation?', steps: [
      'A Violation is a mark on your account, for example for paying more than 24 hours after arrival.',
      'Farmers can see your Violations and finished orders when they answer your order.',
      'You can see your Violations in Profile.',
    ]),
    HelpTopic(title: 'Something is wrong with my order', steps: [
      'Open the order and tap "Report a problem". Say what is wrong.',
      'You can also message the farmer or the delivery company from the order.',
    ]),
    HelpTopic(title: 'How do I find an old order?', steps: [
      'Open Orders and type in the search box: an order number, a crop, a farmer or a delivery company.',
      'Tap the calendar button to show only orders placed on some days. Tap the x on the dates to show all again.',
    ]),
  ],
  GuideRole.logistics: [
    HelpTopic(title: 'How do I take a delivery?', steps: [
      'Open deliveries are orders a farmer accepted that no company has taken yet.',
      'Tap "Choose this delivery" on the ones your company can carry.',
    ]),
    HelpTopic(title: 'How do I plan a trip?', steps: [
      'Tick the deliveries waiting for a trip, in the order you will drop them off.',
      'Tap "Plan a trip", choose a driver and a vehicle and, if you like, an arrival time.',
      'Every trip needs a driver. Add your drivers and vehicles in Vehicles first.',
    ]),
    HelpTopic(title: 'What do I do at the farm and at the buyer?', steps: [
      'At the farm, tap "Picked up at the farm" when the crop is on the truck.',
      'At the buyer, tap "Arrived at the buyer" and take a photo. The buyer then pays in the app.',
      'Trips move by themselves: In transit after the first pickup, Completed when every delivery has arrived.',
    ]),
    HelpTopic(title: 'Can I give a delivery back?', steps: [
      'Yes, for free until the day before its pickup date.',
      'Later than that adds a Violation to your company.',
    ]),
    HelpTopic(title: 'When does my company get paid?', steps: [
      'After the buyer pays, your company\'s share shows in Profile, under Payouts.',
      'Set your company\'s GCash number there, so the money reaches you.',
    ]),
    HelpTopic(title: 'How do I find a delivery?', steps: [
      'On Deliveries, type in the search box: an order number, a crop or a town.',
      'Tap the calendar button to show only deliveries on some days. Tap the x on the dates to show all again.',
    ]),
  ],
};

/// The same for every role.
const List<HelpTopic> _sharedQuestions = [
  HelpTopic(title: 'What if I have no signal?', steps: [
    'The app shows the lists you last saw, with a grey "Offline" bar at the bottom.',
    'A chat message that could not be sent stays in the chat with Retry, even after you leave the chat.',
    'When the signal is back, pull the screen down to load the newest information.',
  ]),
  HelpTopic(title: 'How do I change the language or text size?', steps: [
    'Open Profile and tap Language, or Font size.',
    'Choose English, Filipino or Kapampangan, and the text size you like.',
  ]),
];

/// Opens the Help screen for [role].
Future<void> showHelpCenter(BuildContext context, GuideRole role) {
  return Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HelpCenterScreen(role: role)));
}

/// "How do I…?" questions for one role, with the first-time guide again
/// at the top.
class HelpCenterScreen extends StatelessWidget {
  final GuideRole role;

  const HelpCenterScreen({super.key, required this.role});

  @override
  Widget build(BuildContext context) {
    final colors = FirstTimeGuide.colorsOf(role);
    final questions = [...helpQuestions[role]!, ..._sharedQuestions];
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: pageAppBar(
          title: 'Help',
        ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          OutlinedButton.icon(
            onPressed: () => FirstTimeGuide.show(context, role),
            icon: Icon(Icons.slideshow_rounded, color: colors.dark),
            label: TrText(
              'Show the first-time guide again',
              style: TextStyle(color: colors.dark, fontWeight: FontWeight.bold, fontSize: 15),
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              side: BorderSide(color: colors.dark),
              backgroundColor: AppColors.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          const SizedBox(height: 20),
          TrText(
            'How do I…?',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.text),
          ),
          const SizedBox(height: 8),
          for (final q in questions)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: Theme(
                  // No lines above and below an opened question.
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    iconColor: colors.dark,
                    collapsedIconColor: colors.dark,
                    title: TrText(
                      q.title,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (int i = 0; i < q.steps.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 26,
                                height: 26,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(color: colors.light, shape: BoxShape.circle),
                                child: Text(
                                  '${i + 1}',
                                  textScaler: TextScaler.noScaling,
                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: colors.dark),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TrText(q.steps[i], style: TextStyle(fontSize: 15, height: 1.4, color: AppColors.text)),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: colors.light, borderRadius: BorderRadius.circular(14)),
            child: TrText(
              helpContactLine,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.text),
            ),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const PhotoCreditsScreen()),
            ),
            icon: const Icon(Icons.photo_library_outlined, size: 19),
            label: const TrText('Photo credits'),
          ),
        ],
      ),
    );
  }
}
