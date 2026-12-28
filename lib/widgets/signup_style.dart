import 'package:flutter/material.dart';
import 'app_header.dart';
import 'package:flutter/services.dart';
import 'package:farmm/theme/app_theme.dart';
import '../localization/app_phrases.dart';

/// One look for every sign-up (Farmer, Bulk Buyer, Logistics), the Farmer
/// style: a small bold label above each box, an example inside it, no icon
/// in front, rounded grey borders that turn the role's colour when typing.
class SignUpStyle {
  SignUpStyle._();

  static const double radius = 14;

  static TextStyle get labelStyle => TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.text);

  static OutlineInputBorder _border(Color color, [double width = 1.5]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: BorderSide(color: color, width: width));

  /// The box itself. [hint] is shown inside while it is empty.
  static InputDecoration decoration({
    required Color accent,
    String? hint,
    Widget? suffix,
    bool enabled = true,
  }) =>
      InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: AppColors.textMuted),
        suffixIcon: suffix,
        counterText: '',
        filled: true,
        fillColor: enabled ? AppColors.surface : AppColors.soft,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: _border(AppColors.edge),
        enabledBorder: _border(AppColors.edge),
        disabledBorder: _border(AppColors.line),
        focusedBorder: _border(accent, 2),
        errorBorder: _border(Colors.red.shade400),
        focusedErrorBorder: _border(Colors.red.shade600, 2),
        errorMaxLines: 3,
      );

  /// A Philippine mobile number, the same everywhere: 09 and 9 more digits
  /// (09171234567). Typing anything else is not possible (see
  /// [PhMobileFormatter]).
  static final List<TextInputFormatter> mobileDigits = [PhMobileFormatter()];

  /// The one message for a mobile number that isn't 09 + 9 digits.
  static const String mobileError = 'Enter an 11-digit mobile number starting with 09, e.g. 09171234567.';

  /// A saved number (`+639171234567`) as the field shows it (`09171234567`).
  static String localMobile(String? saved) {
    final digits = (saved ?? '').replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('639') && digits.length == 12) return '0${digits.substring(2)}';
    if (digits.startsWith('9') && digits.length == 10) return '0$digits';
    return saved ?? '';
  }

  /// Null when [value] is 09 and 9 more digits, else [mobileError].
  static String? checkMobile(String? value) =>
      RegExp(r'^09\d{9}$').hasMatch((value ?? '').trim()) ? null : mobileError;

  /// LTO driver's license number: 1 letter, 2 digits, 2 digits and 6
  /// digits, e.g. N01-23-456789 (the dashes are added while typing).
  static final List<TextInputFormatter> licenseDigits = [PhLicenseFormatter()];

  static const String licenseError = 'Enter the license number as printed on the LTO license, e.g. N01-23-456789.';

  /// Null when [value] is a whole LTO license number, else [licenseError].
  static String? checkLicense(String? value) =>
      RegExp(r'^[A-Z]\d{2}-\d{2}-\d{6}$').hasMatch((value ?? '').trim().toUpperCase()) ? null : licenseError;

  /// The main button at the bottom of each step.
  static ButtonStyle button(Color accent) => ElevatedButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: RoleTone.forAccent(accent).onButton,
        minimumSize: const Size(double.infinity, 56),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      );
}

/// A label above a sign-up box. [label] is translated here.
class SignUpLabeled extends StatelessWidget {
  final String label;
  final Widget child;
  final double bottom;

  const SignUpLabeled({super.key, required this.label, required this.child, this.bottom = 18});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(signUpLabel(context.tr(label)), style: SignUpStyle.labelStyle),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

/// The top of every sign-up page: back, "Step 2 of 5 · Farmer sign-up" (or
/// [stepText] on a page outside the steps), and Help, in the role's colour.
PreferredSizeWidget signUpAppBar(
  BuildContext context, {
  required Color accent,
  required String role,
  int? step,
  int? total,
  String? stepText,
  VoidCallback? onBack,
  VoidCallback? onHelp,
  List<Widget> extraActions = const [],
  bool showBack = true,
}) {
  final tone = RoleTone.forAccent(accent);
  return AppBar(
    backgroundColor: tone.head,
    foregroundColor: tone.onHead,
    surfaceTintColor: Colors.transparent,
    systemOverlayStyle: headerOverlay(tone),
    elevation: 0,
    scrolledUnderElevation: 0,
    automaticallyImplyLeading: false,
    shape: headerShape,
    toolbarHeight: 72,
    leadingWidth: 68,
    leading: showBack ? BackButton(onPressed: onBack ?? () => Navigator.maybePop(context)) : null,
    titleSpacing: showBack ? 4 : 20,
    title: TrText(
      step != null && total != null ? 'Step {step} of {total} · {role} sign-up' : '{text} · {role} sign-up',
      values: {'step': step, 'total': total, 'role': context.tr(role), 'text': context.tr(stepText ?? '')},
      maxLines: 2,
      style: TextStyle(color: tone.onHead, fontSize: 16, fontWeight: FontWeight.bold),
    ),
    actions: [
      ...extraActions,
      if (onHelp != null)
        TextButton(
          onPressed: onHelp,
          child: TrText('Help', style: TextStyle(color: tone.onHead, fontWeight: FontWeight.bold)),
        ),
      const SizedBox(width: 8),
    ],
  );
}

/// The bar under the header: one segment per step, done ones in [accent].
class SignUpStepBar extends StatelessWidget {
  final int step;
  final int total;
  final Color accent;

  const SignUpStepBar({super.key, required this.step, required this.total, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.trf('Step {step} of {total}', {'step': step, 'total': total}),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Row(
          children: [
            for (int i = 1; i <= total; i++)
              Expanded(
                child: Container(
                  height: 6,
                  margin: EdgeInsets.only(right: i == total ? 0 : 4),
                  decoration: BoxDecoration(
                    color: i <= step ? accent : AppColors.edge,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The page's title and one line under it.
class SignUpTitle extends StatelessWidget {
  final String title;
  final String subtitle;

  const SignUpTitle(this.title, this.subtitle, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(signUpLabel(context.tr(title)), style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.text)),
          const SizedBox(height: 6),
          TrText(subtitle, style: TextStyle(fontSize: 14, color: AppColors.textMuted, height: 1.35)),
        ],
      ),
    );
  }
}

/// "First Name" -> "First name": one label style everywhere. Words in
/// capitals (ID, TIN, GCash) and the first word are kept as they are.
String signUpLabel(String text) {
  final words = text.split(' ');
  for (var i = 1; i < words.length; i++) {
    final w = words[i];
    final titleCase = w.length > 1 && w[0] == w[0].toUpperCase() && w.substring(1) == w.substring(1).toLowerCase();
    if (titleCase) words[i] = w.toLowerCase();
  }
  return words.join(' ');
}

/// Keeps a mobile number field to 09 + 9 digits: only digits, at most 11,
/// always starting 09. A pasted +63 9xx or 9xx number becomes 09xx.
class PhMobileFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('639')) {
      digits = '0${digits.substring(2)}';
    } else if (digits.startsWith('9')) {
      digits = '0$digits';
    }
    if (digits.isNotEmpty && digits[0] != '0') return oldValue;
    if (digits.length >= 2 && digits[1] != '9') return oldValue;
    if (digits.length > 11) digits = digits.substring(0, 11);
    return TextEditingValue(text: digits, selection: TextSelection.collapsed(offset: digits.length));
  }
}

/// Keeps a driver's license field to the LTO format A12-34-567890: a letter,
/// then 10 digits, with the dashes added as the digits are typed.
class PhLicenseFormatter extends TextInputFormatter {
  /// [raw] in the LTO layout, or null when it can't be one (no letter first,
  /// or a letter after the first character).
  static String? format(String raw) {
    final chars = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (chars.isEmpty) return '';
    if (!RegExp(r'^[A-Z]').hasMatch(chars)) return null;
    var digits = chars.substring(1);
    if (RegExp(r'\D').hasMatch(digits)) return null;
    if (digits.length > 10) digits = digits.substring(0, 10);
    final b = StringBuffer(chars[0]);
    for (var i = 0; i < digits.length; i++) {
      if (i == 2 || i == 4) b.write('-');
      b.write(digits[i]);
    }
    return b.toString();
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    // Dashes are only written before a digit, so Backspace after "N01-23"
    // simply removes digits.
    final formatted = format(newValue.text);
    if (formatted == null) return oldValue;
    return TextEditingValue(text: formatted, selection: TextSelection.collapsed(offset: formatted.length));
  }
}
