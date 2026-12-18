import 'package:flutter/material.dart';
import '../localization/app_phrases.dart';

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
      'After you sign up, the AniHatid team checks your details and documents.',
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
      'You can give a delivery back for free until the day before its pickup date. Later than that adds a Strike to your company.',
      'Vehicles: add your trucks with their maximum load in kg, and your drivers. Every trip needs a driver.',
      'Use the Farmer and Buyer buttons on a delivery to chat about pickup or drop-off.',
      'Pull the screen down to load the newest information.',
    ],
  ),
  'general': HelpTopic(
    title: 'Help',
    steps: [
      'AniHatid connects farmers, bulk buyers and logistics companies.',
      'The app needs an internet connection. The first screen can take up to one minute to load.',
      'If something does not load, check your internet, then go back and try again.',
      'You can change the language and the text size in Settings & Accessibility.',
    ],
  ),
};

/// Shown as the last line of every help page. No phone number, email or
/// link is given here on purpose.
const String helpContactLine = 'For anything else, contact the AniHatid team.';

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
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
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
      : (forBuyer ? const Color(0xFFF57C00) : const Color(0xFF2E7D32));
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
                        color: _lightBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const TrText(
                        helpContactLine,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.black87),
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
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
            decoration: BoxDecoration(color: _lightBg, shape: BoxShape.circle),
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
                style: const TextStyle(fontSize: 16, height: 1.4, color: Colors.black87),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
