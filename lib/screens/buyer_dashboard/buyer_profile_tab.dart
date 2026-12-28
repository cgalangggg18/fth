import 'dart:async';
import '../../widgets/language_picker.dart';
import '../../widgets/app_header.dart';
import '../../widgets/profile_card.dart';
import '../sms_settings_screen.dart';
import '../ratings/my_ratings_screen.dart';
import 'package:farmm/theme/app_theme.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/order_provider.dart';
import 'buyer_strikes_screen.dart';
import '../../providers/settings_provider.dart';
import '../../services/api_constants.dart';
import '../../services/auth_service.dart';
import '../../services/buyer_saved_farmers.dart';
import '../../services/buyer_saved_listings.dart';
import '../../utils/delivery_estimate.dart' show orderDelivered, orderStopped;
import '../../utils/password_validator.dart';
import '../../widgets/help_sheet.dart';
import '../../widgets/password_strength_indicator.dart';
import '../settings_screen.dart';
import 'buyer_blocked_farmers.dart';
import 'buyer_header.dart';
import 'buyer_order_notifications.dart';
import 'buyer_saved_crops_screen.dart';
import 'buyer_session.dart';
import 'buyer_spend_summary_screen.dart';
import 'marketplace_widgets.dart';
import '../../localization/app_phrases.dart';
import '../../utils/capitalize_input.dart';

// The bulk buyer's Profile tab: who is logged in (business and contact
// person), a few numbers about their buying, shortcuts to everything they
// saved, and the account settings with Log out last.
//
// The profile comes from GET /api/businesses/me/ and is changed with
// PATCH /api/businesses/me/ (name, username, new_password).

/// Deeper orange for text on cream (the theme orange is too light there).
const Color _deepOrange = Color(0xFF8A3400);

final NumberFormat _peso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 0);

// --- Reading the profile -----------------------------------------------------

Map<String, dynamic> _currentUser() {
  final raw = AuthService.currentUserData ?? const <String, dynamic>{};
  return raw['user'] is Map ? Map<String, dynamic>.from(raw['user'] as Map) : Map<String, dynamic>.from(raw);
}

String _text(Map<String, dynamic> user, String key) => (user[key] ?? '').toString().trim();

/// "Juan Dela Cruz" (middle name left out), or empty.
String _personName(Map<String, dynamic> user) {
  final full = _text(user, 'full_name');
  if (full.isNotEmpty) return full;
  return [_text(user, 'first_name'), _text(user, 'last_name')].where((s) => s.isNotEmpty).join(' ');
}

/// "JD" from the business name, else the person's name.
String _initials(String name) {
  final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.characters.first.toUpperCase();
  return (parts.first.characters.first + parts[1].characters.first).toUpperCase();
}

/// "+63 917 123 4567" for a Philippine mobile number; anything else as is.
String _formatPhone(String phone) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  String? local;
  if (digits.length == 12 && digits.startsWith('63')) local = digits.substring(2);
  if (digits.length == 11 && digits.startsWith('09')) local = digits.substring(1);
  if (local == null || local.length != 10) return phone;
  return '+63 ${local.substring(0, 3)} ${local.substring(3, 6)} ${local.substring(6)}';
}

class BuyerProfileTab extends StatefulWidget {
  /// Switches the dashboard to another tab (e.g. Orders, Farmers).
  final ValueChanged<int> onOpenTab;

  const BuyerProfileTab({super.key, required this.onOpenTab});

  @override
  State<BuyerProfileTab> createState() => _BuyerProfileTabState();
}

class _BuyerProfileTabState extends State<BuyerProfileTab> {
  bool _refreshing = false;

  /// Loading the account details (name, username, phone) from the server.
  bool _loadingProfile = false;

  /// Why loading the account details failed, or null.
  String? _profileError;

  /// True once the server has sent the account details.
  static bool get _hasProfile => _text(_currentUser(), 'username').isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The numbers on this tab come from the orders.
      Provider.of<OrderProvider>(context, listen: false).load();
      // The details may be missing when the server was asleep at login.
      if (!_hasProfile) _loadProfile();
    });
  }

  /// Loads the account details, trying again a few times while the free
  /// server wakes up (that can take up to a minute).
  Future<void> _loadProfile() async {
    if (_loadingProfile) return;
    setState(() {
      _loadingProfile = true;
      _profileError = null;
    });
    for (var attempt = 0; attempt < 3 && mounted; attempt++) {
      if (attempt > 0) await Future<void>.delayed(const Duration(seconds: 4));
      await AuthService().fetchBusinessProfile();
      if (_hasProfile) break;
      // A refused session won't get better by trying again.
      if (AuthService.sessionExpired.value) break;
    }
    if (!mounted) return;
    if (_hasProfile) unawaited(AuthService.persistSession());
    setState(() {
      _loadingProfile = false;
      _profileError = _hasProfile
          ? null
          : (AuthService.lastBusinessProfileError ?? 'Couldn\'t load your account details.');
    });
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    final orders = Provider.of<OrderProvider>(context, listen: false);
    try {
      await Future.wait([
        AuthService().fetchBusinessProfile(),
        orders.refresh(),
      ]);
      if (mounted) {
        _profileError = _hasProfile ? null : (AuthService.lastBusinessProfileError ?? _profileError);
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _push(Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: TrText(text),
        backgroundColor: BuyerColors.orange,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _editProfile() async {
    // Never show empty boxes: the form starts from the saved details.
    if (!_hasProfile) {
      await _loadProfile();
      if (!mounted) return;
      if (!_hasProfile) {
        _showMessage(_profileError ?? 'Couldn\'t load your account details.');
        return;
      }
    }
    final saved = await _showBuyerSheet<bool>(context, const _EditProfileSheet());
    if (saved == true && mounted) {
      setState(() {});
      _showMessage('Your profile was updated.');
    }
  }

  Future<void> _changePassword() async {
    final changed = await _showBuyerSheet<bool>(context, const _ChangePasswordSheet());
    if (changed == true && mounted) _showMessage('Your password was changed.');
  }

  @override
  Widget build(BuildContext context) {
    final user = _currentUser();
    final orders = context.watch<OrderProvider>();

    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: buyerAppBar(
        title: 'Profile',
        subtitle: 'Your business account',
        flat: true,
        actions: const [BuyerCartButton(), BuyerNotificationBell()],
      ),
      body: RefreshIndicator(
        color: BuyerColors.orange,
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 28),
          children: [
            _AccountCard(
              user: user,
              onEdit: _editProfile,
              loading: _loadingProfile,
              error: _profileError,
              onRetry: _loadProfile,
              orders: orders,
              onOpenOrders: () => widget.onOpenTab(BuyerSession.ordersTab),
              onOpenSpend: () => _push(const BuyerSpendSummaryScreen()),
              onOpenSaved: () => _push(const SavedCropsScreen()),
            ),
            const SizedBox(height: 22),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
            const _SectionTitle('My buying'),
            _MenuCard(rows: [
              _MenuRow(
                icon: Icons.receipt_long_outlined,
                title: 'My orders',
                subtitle: 'Track deliveries, rate farmers, buy again',
                onTap: () => widget.onOpenTab(BuyerSession.ordersTab),
              ),
              _MenuRow(
                icon: Icons.insights_outlined,
                title: 'Spend summary & watchlist',
                subtitle: 'Monthly spending and harvest alerts',
                onTap: () => _push(const BuyerSpendSummaryScreen()),
              ),
              _MenuRow(
                icon: Icons.favorite_border,
                title: 'Saved crops',
                onTap: () => _push(const SavedCropsScreen()),
              ),
              _MenuRow(
                icon: Icons.bookmark_border,
                title: 'Saved farmers',
                subtitle: 'Farmers you saved with the heart',
                onTap: () {
                  BuyerSession.showSavedFarmers.value = true;
                  widget.onOpenTab(BuyerSession.farmersTab);
                },
              ),
              _MenuRow(
                icon: Icons.block,
                title: 'Blocked farmers',
                onTap: () => _push(const BlockedFarmersScreen()),
              ),
              _MenuRow(
                icon: Icons.sms_outlined,
                title: 'Text messages and alerts',
                subtitle: 'Order updates by SMS',
                onTap: () => _push(const SmsSettingsScreen()),
              ),
              _MenuRow(
                icon: Icons.star_outline_rounded,
                title: 'Ratings',
                subtitle: 'Rate your Orders, and see how others rated you',
                onTap: () => _push(const MyRatingsScreen()),
              ),
              _MenuRow(
                icon: Icons.flag_outlined,
                title: 'Violations',
                subtitle: 'Your standing as a buyer',
                onTap: () => _push(const BuyerStrikesScreen()),
              ),
            ]),
            const SizedBox(height: 22),
            const _SectionTitle('Account & settings'),
            _MenuCard(rows: [
              _MenuRow(icon: Icons.person_outline, title: 'Edit profile', onTap: _editProfile),
              _MenuRow(icon: Icons.lock_outline, title: 'Change password', onTap: _changePassword),
              _MenuRow(
                icon: Icons.language,
                title: 'Language',
                value: currentLanguageName(context),
                onTap: () => showLanguagePicker(context),
              ),
              _MenuRow(
                icon: Icons.text_fields,
                title: 'Font size',
                value: context.watch<SettingsProvider>().fontSizeOption.label,
                onTap: () => _push(const SettingsScreen(forBuyer: true)),
              ),
              _MenuRow(
                icon: Icons.help_outline,
                title: 'Help',
                onTap: () => showHelpCenter(context, GuideRole.buyer),
              ),
            ]),
            const SizedBox(height: 16),
            _MenuCard(rows: [
              _MenuRow(
                icon: Icons.logout,
                title: 'Log out',
                danger: true,
                onTap: () => BuyerSession.confirmLogout(context),
              ),
            ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Account card ------------------------------------------------------------

class _AccountCard extends StatelessWidget {
  final Map<String, dynamic> user;
  final VoidCallback onEdit;

  /// The account details are loading, or why they couldn't be loaded.
  final bool loading;
  final String? error;
  final VoidCallback onRetry;
  final OrderProvider orders;
  final VoidCallback onOpenOrders;
  final VoidCallback onOpenSpend;
  final VoidCallback onOpenSaved;

  const _AccountCard({
    required this.user,
    required this.onEdit,
    this.loading = false,
    this.error,
    required this.onRetry,
    required this.orders,
    required this.onOpenOrders,
    required this.onOpenSpend,
    required this.onOpenSaved,
  });

  @override
  Widget build(BuildContext context) {
    final business = BuyerSession.businessName() ?? 'Bulk buyer account';
    final person = _personName(user);
    final username = _text(user, 'username');
    final phone = _text(user, 'phone_number');
    final email = _text(user, 'email');
    final noDetails = username.isEmpty && phone.isEmpty && email.isEmpty;

    final now = DateTime.now();
    var active = 0;
    double spent = 0;
    for (final o in orders.orders) {
      if (orderStopped(o)) continue;
      if (!orderDelivered(o)) active++;
      final created = o.createdAt?.toLocal();
      if (created != null && created.year == now.year && created.month == now.month) {
        spent += o.total ?? 0;
      }
    }
    final waiting = !orders.hasLoaded;

    return ListenableBuilder(
      listenable: Listenable.merge([SavedListings.instance, SavedFarmers.instance]),
      builder: (context, _) {
        final saved = SavedListings.instance.ids.length + SavedFarmers.instance.ids.length;
        return ProfileCard(
          name: business,
          initials: _initials(business),
          underName: [
            if (person.isNotEmpty && person.toLowerCase() != business.toLowerCase()) ...[
              const SizedBox(height: 2),
              Text(person, style: TextStyle(fontSize: 14, color: AppColors.textMuted)),
            ],
          ],
          lines: [
            if (username.isNotEmpty) (Icons.alternate_email, username),
            if (phone.isNotEmpty) (Icons.phone_outlined, _formatPhone(phone)),
            if (email.isNotEmpty) (Icons.mail_outline, email),
          ],
          notice: !noDetails
              ? null
              : loading
                  ? const Row(
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: BuyerColors.orange),
                        ),
                        SizedBox(width: 10),
                        Expanded(child: TrText('Loading your account details…')),
                      ],
                    )
                  : error != null
                      ? Row(
                          children: [
                            const Icon(Icons.cloud_off_outlined, size: 18),
                            const SizedBox(width: 8),
                            Expanded(child: TrText(error!)),
                            TextButton(onPressed: onRetry, child: const TrText('Try again')),
                          ],
                        )
                      : const TrText('Pull down to load your account details.'),
          stats: [
            (value: waiting ? '—' : '$active', label: 'Active orders', onTap: onOpenOrders),
            (value: waiting ? '—' : _peso.format(spent), label: 'Spent this month', onTap: onOpenSpend),
            (value: '$saved', label: 'Saved', onTap: onOpenSaved),
          ],
          onEdit: onEdit,
        );
      },
    );
  }
}

// --- Menu --------------------------------------------------------------------

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SectionTitle(text),
    );
  }
}

class _MenuRow {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final VoidCallback onTap;
  final bool danger;

  const _MenuRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.value,
    this.danger = false,
  });
}

class _MenuCard extends StatelessWidget {
  final List<_MenuRow> rows;

  const _MenuCard({required this.rows});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 60, color: AppColors.line),
            _buildRow(rows[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildRow(_MenuRow row) {
    final color = row.danger ? Colors.red.shade600 : AppColors.strong;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: row.onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: row.danger ? Colors.red.shade50 : AppColors.soft,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(row.icon, size: 20, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TrText(
                        row.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: row.danger ? Colors.red.shade600 : AppColors.text,
                        ),
                      ),
                      if (row.subtitle != null) ...[
                        const SizedBox(height: 2),
                        TrText(row.subtitle!, style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
                      ],
                    ],
                  ),
                ),
                if (row.value != null) ...[
                  const SizedBox(width: 8),
                  TrText(row.value!, style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
                ],
                if (!row.danger) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right, color: Colors.grey.shade400),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// --- Saving to PATCH /api/businesses/me/ ---------------------------------------

/// What the server said about a profile change.
class _SaveResult {
  final bool ok;

  /// Field name -> server message (e.g. username: "This username is already in use.").
  final Map<String, String> fieldErrors;
  final String? message;

  const _SaveResult({required this.ok, this.fieldErrors = const {}, this.message});
}

String? _joined(dynamic value) {
  if (value == null) return null;
  final text = value is List ? value.map((v) => v.toString()).join(' ') : value.toString();
  return text.trim().isEmpty ? null : text.trim();
}

Future<_SaveResult> _patchProfile(Map<String, dynamic> changes) async {
  final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.businessMeEndpoint}');
  try {
    final response = await AuthService.sendAuthorized(
      () => http
          .patch(url, headers: AuthService.authenticatedHeaders, body: jsonEncode(changes))
          // The free server can take up to a minute to wake up.
          .timeout(const Duration(seconds: 70)),
    );

    Map<String, dynamic> body = const {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {
      // Not JSON: the general message below is used.
    }

    if (response.statusCode == 200) {
      // The server sends the saved profile back; keep it for the whole app.
      final saved = Map<String, dynamic>.from(body)..remove('new_password');
      // A new password comes back with a fresh token pair (the old ones stop working).
      AuthService.keepNewTokens(saved);
      AuthService.currentUserData = {...?AuthService.currentUserData, ...saved};
      unawaited(AuthService.persistSession());
      return const _SaveResult(ok: true);
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      return const _SaveResult(ok: false, message: 'Your session has expired. Please log in again.');
    }

    final fieldErrors = <String, String>{};
    for (final key in const ['first_name', 'middle_name', 'last_name', 'username', 'new_password']) {
      final error = _joined(body[key]);
      if (error != null) fieldErrors[key] = error;
    }
    return _SaveResult(
      ok: false,
      fieldErrors: fieldErrors,
      message: _joined(body['detail']) ??
          (fieldErrors.isEmpty
              ? 'The server didn\'t save the change (HTTP ${response.statusCode}). Please try again.'
              : null),
    );
  } on TimeoutException {
    return const _SaveResult(ok: false, message: 'The server took too long to answer. Nothing was changed.');
  } catch (e) {
    debugPrint('PATCH businesses/me failed: ${e.runtimeType}');
    return const _SaveResult(ok: false, message: 'Couldn\'t reach the server. Check your connection and try again.');
  }
}

// --- Sheets --------------------------------------------------------------------

Future<T?> _showBuyerSheet<T>(BuildContext context, Widget sheet) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => sheet,
  );
}

/// Title row, fields and the save button of a profile sheet.
class _SheetFrame extends StatelessWidget {
  final String title;
  final String? intro;
  final List<Widget> children;
  final String saveLabel;
  final bool saving;
  final VoidCallback onSave;
  final String? error;

  const _SheetFrame({
    required this.title,
    required this.children,
    required this.saveLabel,
    required this.saving,
    required this.onSave,
    this.intro,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: AppColors.edge, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TrText(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                    onPressed: saving ? null : () => Navigator.pop(context),
                  ),
                ],
              ),
              if (intro != null) ...[
                TrText(intro!, style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
                const SizedBox(height: 14),
              ],
              ...children,
              if (error != null) ...[
                const SizedBox(height: 4),
                TrText(error!, style: TextStyle(color: AppColors.ink(Colors.red.shade700), fontSize: 13)),
              ],
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: saving ? null : onSave,
                style: ElevatedButton.styleFrom(
                  backgroundColor: BuyerColors.orange,
                  foregroundColor: BuyerColors.onOrange,
                  elevation: 0,
                  minimumSize: const Size(48, 50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: saving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: BuyerColors.onOrange),
                      )
                    : TrText(saveLabel, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

InputDecoration _fieldDecoration(String label, {IconData? icon, String? error, Widget? suffix}) {
  OutlineInputBorder border(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color),
      );
  return InputDecoration(
    labelText: label,
    errorText: error,
    errorMaxLines: 3,
    prefixIcon: icon == null ? null : Icon(icon, color: BuyerColors.dark),
    suffixIcon: suffix,
    filled: true,
    fillColor: const Color(0xFFFFFBF5),
    border: border(const Color(0xFFE0E0E0)),
    enabledBorder: border(const Color(0xFFE0E0E0)),
    focusedBorder: border(BuyerColors.orange),
    floatingLabelStyle: const TextStyle(color: _deepOrange),
  );
}

class _EditProfileSheet extends StatefulWidget {
  const _EditProfileSheet();

  @override
  State<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<_EditProfileSheet> {
  late final Map<String, dynamic> _user = _currentUser();
  late final _first = TextEditingController(text: _text(_user, 'first_name'));
  late final _middle = TextEditingController(text: _text(_user, 'middle_name'));
  late final _last = TextEditingController(text: _text(_user, 'last_name'));
  late final _username = TextEditingController(text: _text(_user, 'username'));

  bool _saving = false;
  Map<String, String> _errors = const {};
  String? _message;

  @override
  void dispose() {
    _first.dispose();
    _middle.dispose();
    _last.dispose();
    _username.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final first = _first.text.trim();
    final middle = _middle.text.trim();
    final last = _last.text.trim();
    final username = _username.text.trim();

    final errors = <String, String>{
      if (first.isEmpty) 'first_name': 'Enter your first name.',
      if (last.isEmpty) 'last_name': 'Enter your last name.',
      if (username.isEmpty)
        'username': 'Enter a username.'
      else if (username.contains(RegExp(r'\s')))
        'username': 'A username can\'t have spaces.',
    };
    if (errors.isNotEmpty) {
      setState(() {
        _errors = errors;
        _message = null;
      });
      return;
    }

    // Only what changed is sent.
    final changes = <String, dynamic>{
      if (first != _text(_user, 'first_name')) 'first_name': first,
      if (middle != _text(_user, 'middle_name')) 'middle_name': middle,
      if (last != _text(_user, 'last_name')) 'last_name': last,
      if (username != _text(_user, 'username')) 'username': username,
    };
    if (changes.isEmpty) {
      Navigator.pop(context, false);
      return;
    }

    setState(() {
      _saving = true;
      _errors = const {};
      _message = null;
    });
    final result = await _patchProfile(changes);
    if (!mounted) return;
    if (result.ok) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _errors = result.fieldErrors;
      _message = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      title: 'Edit profile',
      intro: 'The contact person for this business account. '
          'The business name and documents can\'t be changed here.',
      saveLabel: 'Save changes',
      saving: _saving,
      onSave: _save,
      error: _message,
      children: [
        TextField(
          inputFormatters: [CapitalizeInput.words],
          controller: _first,
          enabled: !_saving,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: _fieldDecoration('First name', icon: Icons.person_outline, error: _errors['first_name']),
        ),
        const SizedBox(height: 12),
        TextField(
          inputFormatters: [CapitalizeInput.words],
          controller: _middle,
          enabled: !_saving,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: _fieldDecoration('Middle name (optional)', icon: Icons.person_outline, error: _errors['middle_name']),
        ),
        const SizedBox(height: 12),
        TextField(
          inputFormatters: [CapitalizeInput.words],
          controller: _last,
          enabled: !_saving,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: _fieldDecoration('Last name', icon: Icons.person_outline, error: _errors['last_name']),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _username,
          enabled: !_saving,
          autocorrect: false,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
          decoration: _fieldDecoration('Username', icon: Icons.alternate_email, error: _errors['username']),
        ),
      ],
    );
  }
}

class _ChangePasswordSheet extends StatefulWidget {
  const _ChangePasswordSheet();

  @override
  State<_ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends State<_ChangePasswordSheet> {
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _show = false;
  bool _saving = false;
  String? _newError;
  String? _confirmError;
  String? _message;

  @override
  void dispose() {
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final password = _new.text;
    final newError = PasswordValidator.validatePasswordString(password);
    final confirmError = _confirm.text != password ? 'The passwords don\'t match.' : null;
    if (newError != null || confirmError != null) {
      setState(() {
        _newError = newError;
        _confirmError = confirmError;
        _message = null;
      });
      return;
    }

    setState(() {
      _saving = true;
      _newError = null;
      _confirmError = null;
      _message = null;
    });
    final result = await _patchProfile({'new_password': password});
    if (!mounted) return;
    if (result.ok) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _newError = result.fieldErrors['new_password'];
      _message = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final eye = IconButton(
      tooltip: _show ? 'Hide password' : 'Show password',
      icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: AppColors.grey),
      onPressed: () => setState(() => _show = !_show),
    );
    return _SheetFrame(
      title: 'Change password',
      intro: 'You stay logged in on this phone. Use the new password the next time you log in.',
      saveLabel: 'Change password',
      saving: _saving,
      onSave: _save,
      error: _message,
      children: [
        TextField(
          controller: _new,
          enabled: !_saving,
          obscureText: !_show,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() => _newError = null),
          decoration: _fieldDecoration('New password', icon: Icons.lock_outline, error: _newError, suffix: eye),
        ),
        const SizedBox(height: 8),
        PasswordStrengthIndicator(password: _new.text),
        const SizedBox(height: 12),
        TextField(
          controller: _confirm,
          enabled: !_saving,
          obscureText: !_show,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
          decoration: _fieldDecoration('Confirm new password', icon: Icons.lock_outline, error: _confirmError),
        ),
      ],
    );
  }
}
