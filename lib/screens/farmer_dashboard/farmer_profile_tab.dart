import 'dart:math';
import 'crop_proposals_screen.dart';
import '../../widgets/signup_style.dart';
import '../../services/farmer_insights_service.dart';
import '../sms_settings_screen.dart';
import 'farmer_analytics_screen.dart';
import '../ratings/my_ratings_screen.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../../services/payout_service.dart' show PayoutRole;
import '../payouts_screen.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/farmer_listing_model.dart';
import '../../models/notification_model.dart';
import '../../models/sales_report.dart';
import '../../providers/locale_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/auth_service.dart';
import '../../services/farm_service.dart';
import '../../services/listing_management_service.dart';
import '../../widgets/drop_section.dart' show DropArrow, DropCard;
import '../../widgets/help_sheet.dart';
import '../../widgets/notification_bell_button.dart';
import '../settings_screen.dart';
import 'change_password_sheet.dart';
import 'farm_form_sheet.dart';
import 'farmer_orders_tab.dart';
import 'form_back_guard.dart';
import 'sales_report_screen.dart';
import '../../localization/app_phrases.dart';
import '../../services/farmer_order_auto_reply.dart';
import '../../utils/capitalize_input.dart';

/// The farmer's Profile tab, from top to bottom: who I am, this month's
/// sales, what is still missing, my farms, account & settings.
class FarmerProfileTab extends StatefulWidget {
  final Map<String, dynamic>? initialUser;
  final VoidCallback onLogout;
  final VoidCallback? onFarmsChanged;

  /// The dashboard's real listings, or null while they haven't loaded yet.
  /// Active-crop counts come from these.
  final List<FarmerListingModel>? listings;

  /// Lets the bell open the Orders tab or a listing from an alert.
  final ValueChanged<NotificationModel>? onAlertSelected;

  /// The dashboard's orders, for the "This month" card and the Monthly
  /// Sales Report. The card is hidden when null.
  final FarmerOrdersController? ordersController;

  /// Crop calendars the dashboard has loaded so far, by listing id. Used to
  /// find crops that have no harvest date yet.
  final Map<String, ListingCalendar>? calendars;

  /// Opens the dashboard's "publish a crop" form.
  final VoidCallback? onPublishCrop;

  /// Switches the dashboard to the Crops tab.
  final VoidCallback? onOpenCrops;

  const FarmerProfileTab({
    super.key,
    this.initialUser,
    required this.onLogout,
    this.onFarmsChanged,
    this.listings,
    this.onAlertSelected,
    this.ordersController,
    this.calendars,
    this.onPublishCrop,
    this.onOpenCrops,
  });

  @override
  State<FarmerProfileTab> createState() => _FarmerProfileTabState();
}

/// One line of the "Finish your profile" card.
class _ProfileStep {
  final IconData icon;
  final String title;
  final String hint;
  final VoidCallback onTap;

  const _ProfileStep({required this.icon, required this.title, required this.hint, required this.onTap});
}

class _FarmerProfileTabState extends State<FarmerProfileTab> {
  static const Color _primaryGreen = Color(0xFF4CAF50);
  static const Color _darkGreen = Color(0xFF2E7D32);
  static const Color _lightGreenBg = Color(0xFFE8F5E9);

  /// The open farm; opening one closes the other.
  int? _openFarmId;

  /// Shown when the farmer looks at the mobile number in Edit profile: the
  /// server does not change it from this form.
  static const String _phoneNotice =
      'Your mobile number can\'t be changed in the app yet. Contact the FTH team.';

  /// The app's languages, by language code.
  static const Map<String, String> _languageNames = {
    'en': 'English',
    'fil': 'Filipino',
    'pam': 'Kapampangan',
  };

  /// Same peso format as the Monthly Sales Report.
  static final NumberFormat _peso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);

  Map<String, dynamic>? _userData;

  @override
  void initState() {
    super.initState();
    _userData = widget.initialUser;
    _refreshProfile();
  }

  Future<void> _refreshProfile() async {
    final fetched = await AuthService().fetchFarmerProfileAndFarm();
    if (fetched != null && mounted) {
      setState(() => _userData = fetched);
    }
  }

  // --- Reading the profile ---------------------------------------------------

  String _formatCngPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('63') && digits.length == 12) {
      return '+63 ${digits.substring(2, 5)} ${digits.substring(5, 8)} ${digits.substring(8)}';
    }
    if (digits.startsWith('9') && digits.length == 10) {
      return '+63 ${digits.substring(0, 3)} ${digits.substring(3, 6)} ${digits.substring(6)}';
    }
    if (digits.startsWith('09') && digits.length == 11) {
      return '+63 ${digits.substring(1, 4)} ${digits.substring(4, 7)} ${digits.substring(7)}';
    }
    return raw.isEmpty ? 'Not provided' : raw;
  }

  String _getCngInitials(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'FM';
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    return trimmed.substring(0, min(2, trimmed.length)).toUpperCase();
  }

  /// Listings visible to buyers, optionally only on [farmId]. Null while the
  /// dashboard's listings haven't loaded, so the UI shows a dash, not a guess.
  List<FarmerListingModel>? _activeListings({int? farmId}) {
    final listings = widget.listings;
    if (listings == null) return null;
    return listings.where((l) => l.isActive && (farmId == null || l.farmId == farmId)).toList();
  }

  /// Active crops whose calendar is loaded and has no harvest date. Crops
  /// whose calendar hasn't loaded yet are not counted (no guessing).
  int _cropsWithoutHarvestDate() {
    final calendars = widget.calendars;
    final active = _activeListings();
    if (calendars == null || active == null) return 0;
    return active.where((l) {
      final calendar = calendars[l.listingId];
      return calendar != null && calendar.harvestingStart == null;
    }).length;
  }

  /// is_verified from /api/farmers/me/ (1/0 or true/false); null when absent.
  static bool? _isVerified(Map<String, dynamic> user) {
    final raw = user['is_verified'] ?? user['verified'];
    if (raw == null) return null;
    if (raw is bool) return raw;
    if (raw is num) return raw != 0;
    final text = raw.toString().trim().toLowerCase();
    if (text == 'true' || text == '1') return true;
    if (text == 'false' || text == '0') return false;
    return null;
  }

  static String _displayName(Map<String, dynamic> user) {
    final full = (user['full_name'] ?? user['name'] ?? '').toString().trim();
    if (full.isNotEmpty) return full;
    final first = (user['first_name'] ?? '').toString().trim();
    final last = (user['last_name'] ?? '').toString().trim();
    final joined = '$first $last'.trim();
    if (joined.isNotEmpty) return joined;
    final username = (user['username'] ?? '').toString().trim();
    return username.isNotEmpty ? username : 'Farmer';
  }

  /// "March 2025" from the account's join date, or null. /api/farmers/me/
  /// does not send a join date today, so this line stays hidden until it does.
  static String? _memberSince(Map<String, dynamic> user) {
    final raw = user['date_joined'] ?? user['created_at'] ?? user['date_created'];
    if (raw == null) return null;
    final date = DateTime.tryParse(raw.toString());
    return date == null ? null : DateFormat('MMMM y').format(date.toLocal());
  }

  // --- Reading a farm --------------------------------------------------------

  /// False when the farm has no name of its own (the app then calls it
  /// "Farm #34").
  static bool _hasRealName(FarmModel farm) {
    final name = farm.name.trim();
    return name.isNotEmpty && name.toLowerCase() != 'farm #${farm.id}';
  }

  static String _farmTitle(FarmModel farm) => _hasRealName(farm) ? farm.name.trim() : 'Farm #${farm.id}';

  /// "Brgy. San Jose, Arayat, Pampanga"; empty when none of the three is set.
  static String _shortLocation(FarmAddress address) {
    return [
      if (address.barangay.isNotEmpty) 'Brgy. ${address.barangay}',
      if (address.municipalityCity.isNotEmpty) address.municipalityCity,
      if (address.province.isNotEmpty) address.province,
    ].join(', ');
  }

  // --- Actions ---------------------------------------------------------------

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: TrText(text),
        backgroundColor: _darkGreen,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _addFarm() async {
    // Adding a farm selects it in FarmService; keep the farmer's own Home filter.
    final previous = FarmService.instance.selectedFarm;
    final added = await showFarmFormSheet(context: context);
    if (!added || !mounted) return;
    FarmService.instance.selectFarm(previous);
    widget.onFarmsChanged?.call();
    _showMessage('New farm added to your account.');
  }

  Future<void> _editFarm(FarmModel farm) async {
    final updated = await showFarmFormSheet(context: context, existingFarm: farm);
    if (!updated || !mounted) return;
    widget.onFarmsChanged?.call();
    _showMessage('Farm details updated.');
  }

  /// `POST v2/me/phone/`: the new number must be checked by Staff again,
  /// so the account is signed out until it is verified.
  Future<void> _changePhone() async {
    final password = TextEditingController();
    final phone = TextEditingController();
    String? error;
    var saving = false;
    final done = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const TrText('Change phone number'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TrText(
                  'FTH Staff must verify the new number. Until then you are signed out and can\'t sign in. '
                  'A new verification code is mailed to you.',
                  style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  inputFormatters: SignUpStyle.mobileDigits,
                  decoration: InputDecoration(
                    labelText: context.tr('New mobile number'),
                    hintText: '09171234567',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: password,
                  obscureText: true,
                  decoration: InputDecoration(labelText: context.tr('Current password'), border: const OutlineInputBorder()),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  TrText(error!, style: TextStyle(color: Colors.red.shade700, fontSize: 13)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _darkGreen),
              onPressed: saving
                  ? null
                  : () async {
                      final problem = SignUpStyle.checkMobile(phone.text);
                      if (problem != null || password.text.isEmpty) {
                        setLocal(() => error = problem ?? 'Enter your current password.');
                        return;
                      }
                      setLocal(() {
                        saving = true;
                        error = null;
                      });
                      final failed = await FarmerAccountService.changePhone(currentPassword: password.text, phone: phone.text);
                      if (!ctx.mounted) return;
                      if (failed == null) {
                        Navigator.pop(ctx, true);
                      } else {
                        setLocal(() {
                          saving = false;
                          error = failed;
                        });
                      }
                    },
              child: const TrText('Change number'),
            ),
          ],
        ),
      ),
    );
    if (done != true || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const TrText('Phone number changed'),
        content: const TrText(
          'Staff will check the new number and mail you a verification code. You can sign in again once your account is verified.',
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const TrText('OK'))],
      ),
    );
    if (!mounted) return;
    widget.onLogout();
  }

  Future<void> _changePassword(Map<String, dynamic> user) async {
    final changed = await showChangePasswordSheet(
      context,
      name: _displayName(user),
      username: (user['username'] ?? '').toString(),
    );
    if (changed && mounted) _showMessage('Your password was changed.');
  }

  void _openSalesReport(FarmerOrdersController controller) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SalesReportScreen(controller: controller)),
    );
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const SettingsScreen()),
    );
  }

  /// A small list of the app's languages; tapping one changes the app right away.
  void _pickLanguage() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        final localeProvider = Provider.of<LocaleProvider>(sheetCtx);
        final current = localeProvider.locale.languageCode;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(12, 8, 0, 0),
                        child: TrText(
                          'Language',
                          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(sheetCtx),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                for (final entry in _languageNames.entries)
                  ListTile(
                    minTileHeight: 56,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    leading: Icon(
                      entry.key == current ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                      color: entry.key == current ? _darkGreen : Colors.grey,
                    ),
                    title: TrText(
                      entry.value,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: entry.key == current ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                    selected: entry.key == current,
                    selectedColor: _darkGreen,
                    onTap: () {
                      localeProvider.setLocale(Locale(entry.key));
                      Navigator.pop(sheetCtx);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showEditCngProfileSheet(BuildContext context, Map<String, dynamic> user) {
    final nameCtrl = TextEditingController(text: _displayName(user) == 'Farmer' ? '' : _displayName(user));
    final usernameCtrl = TextEditingController(
      text: (user['username'] ?? '').toString().trim(),
    );

    // The mobile number is shown but can't be edited here: the server ignores
    // a new number sent with the profile, so the form must not pretend to
    // save one.
    final rawPhone = (user['phone_number'] ?? user['phone'] ?? '').toString().trim();
    final phoneCtrl = TextEditingController(text: rawPhone.isEmpty ? '' : _formatCngPhone(rawPhone));

    bool isSavingCng = false;
    String? cngError;

    // What the form started with, to tell whether Back would lose anything.
    final fields = [nameCtrl, usernameCtrl];
    final initialTexts = [for (final c in fields) c.text.trim()];
    bool hasChanges() {
      for (var i = 0; i < fields.length; i++) {
        if (fields[i].text.trim() != initialTexts[i]) return true;
      }
      return false;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      // Back, X or a tap outside closes it (asking first about unsaved input).
      enableDrag: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (innerCtx, setModalState) {
            OutlineInputBorder inputBorder({Color color = const Color(0xFFD0D7DE)}) =>
                OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: color),
                );

            final form = Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(innerCtx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: TrText(
                            'Edit Farmer Profile',
                            style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: 'Close',
                          // Same as Back: waits while saving, asks about unsaved input.
                          onPressed: () => Navigator.maybePop(sheetCtx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      inputFormatters: [CapitalizeInput.words],
                      controller: nameCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: 'Display Name / Full Name',
                        hintText: 'e.g. Cee Malonzo',
                        prefixIcon: const Icon(Icons.person_outline, color: _primaryGreen),
                        border: inputBorder(),
                        focusedBorder: inputBorder(color: _darkGreen),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: usernameCtrl,
                      decoration: InputDecoration(
                        labelText: 'Username',
                        hintText: 'e.g. farmer_cee',
                        prefixIcon: const Icon(Icons.alternate_email, color: _primaryGreen),
                        border: inputBorder(),
                        focusedBorder: inputBorder(color: _darkGreen),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: phoneCtrl,
                      // Shown only; see the note under the field.
                      readOnly: true,
                      enableInteractiveSelection: false,
                      style: TextStyle(color: AppColors.ink(Colors.grey.shade700)),
                      decoration: InputDecoration(
                        labelText: 'Mobile Number',
                        hintText: 'No mobile number yet',
                        helperText: _phoneNotice,
                        helperMaxLines: 4,
                        filled: true,
                        fillColor: AppColors.pale(Colors.grey.shade100),
                        prefixIcon: Icon(Icons.phone_android, color: AppColors.ink(Colors.grey.shade600)),
                        suffixIcon: Icon(Icons.lock_outline, color: AppColors.ink(Colors.grey.shade600), size: 18),
                        border: inputBorder(),
                        enabledBorder: inputBorder(),
                        focusedBorder: inputBorder(),
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (cngError != null && cngError!.isNotEmpty) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: AppColors.pale(Colors.red.shade50),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.red.shade200),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline, color: Colors.redAccent, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TrText(
                                cngError!,
                                style: const TextStyle(fontSize: 12, color: Colors.red, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: isSavingCng
                            ? null
                            : () async {
                                final nameVal = nameCtrl.text.trim();
                                if (nameVal.isEmpty) {
                                  setModalState(() {
                                    cngError = 'Please enter your display name.';
                                  });
                                  return;
                                }

                                setModalState(() {
                                  isSavingCng = true;
                                  cngError = null;
                                });

                                // If the save fails, put the old profile back in place: this
                                // tab and the dashboard hold the same currentUserData map, so
                                // restore its contents (not just the reference).
                                final original = AuthService.currentUserData;
                                final before = original == null ? null : Map<String, dynamic>.from(original);
                                // The number is sent back exactly as the server gave it.
                                final result = await AuthService().updateCngFarmerProfile(
                                  fullName: nameVal,
                                  username: usernameCtrl.text.trim(),
                                  phoneNumber: rawPhone,
                                );
                                final savedOnServer = result.success;
                                if (!savedOnServer) {
                                  if (original != null && before != null) {
                                    original
                                      ..clear()
                                      ..addAll(before);
                                  }
                                  AuthService.currentUserData = original;
                                }

                                if (!sheetCtx.mounted || !mounted) return;

                                if (savedOnServer) {
                                  setModalState(() => isSavingCng = false);
                                  setState(() {
                                    _userData = result.updatedUser ?? AuthService.currentUserData;
                                  });
                                  widget.onFarmsChanged?.call();
                                  Navigator.pop(sheetCtx);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: TrText('✅ Farmer profile updated successfully!'),
                                      backgroundColor: _darkGreen,
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                } else {
                                  setModalState(() {
                                    isSavingCng = false;
                                    cngError = result.message;
                                  });
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _primaryGreen,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(48, 50),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: isSavingCng
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : const TrText(
                                'Save Profile Changes',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            );
            return FormBackGuard(isSheet: true, saving: isSavingCng, hasChanges: hasChanges, child: form);
          },
        );
      },
    );
  }

  // --- The page --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final rawUser = _userData ?? widget.initialUser ?? AuthService.currentUserData ?? {};
    final Map<String, dynamic> user = rawUser['user'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(rawUser['user'] as Map)
        : rawUser;
    final phone = (user['phone_number'] ?? user['phone'] ?? '').toString().trim();
    final ordersController = widget.ordersController;

    return AnimatedBuilder(
      animation: FarmService.instance,
      builder: (context, _) {
        final farmService = FarmService.instance;
        final farms = farmService.farms;
        final steps = _profileSteps(user, farms, phone);

        return RefreshIndicator(
          color: _darkGreen,
          onRefresh: () async {
            await Future.wait([
              farmService.fetchFarms(),
              _refreshProfile(),
            ]);
            // Lets the dashboard reload listings and orders, which the crop
            // counts and the "This month" card use.
            widget.onFarmsChanged?.call();
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
            children: [
              // 1. Title and the notification bell.
              Row(
                children: [
                  Expanded(
                    child: TrText(
                      'My Profile',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: AppColors.text),
                    ),
                  ),
                  NotificationBellButton(onAlertSelected: widget.onAlertSelected),
                ],
              ),
              const SizedBox(height: 8),

              // 2. Who I am.
              _buildProfileCard(user, farms, phone),
              const SizedBox(height: 16),

              // 3. This month's sales.
              if (ordersController != null) ...[
                _buildThisMonthCard(ordersController),
                const SizedBox(height: 16),
              ],

              // 4. What is still missing (hidden when nothing is).
              if (steps.isNotEmpty) ...[
                _buildStepsCard(steps),
                const SizedBox(height: 16),
              ],

              // 5. My farms.
              const SizedBox(height: 4),
              _buildFarmsHeader(farms.length),
              const SizedBox(height: 12),
              if (farmService.isLoading && farms.isEmpty)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(color: _primaryGreen),
                  ),
                )
              else if (farms.isEmpty && farmService.lastError != null)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.pale(Colors.red.shade50),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.red.shade100),
                  ),
                  child: Column(
                    children: [
                      TrText(
                        'Couldn\'t load your farms. ${farmService.lastError}',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.red.shade700)),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: _darkGreen,
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: farmService.isLoading ? null : farmService.fetchFarms,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const TrText('Try again'),
                      ),
                    ],
                  ),
                )
              else if (farms.isEmpty)
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: const TrText(
                    'No farms registered yet. Tap "Add Farm" to add your first farm.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey),
                  ),
                )
              else
                for (final farm in farms)
                  DropCard(
                    key: ValueKey('farm-${farm.id}'),
                    open: _openFarmId == farm.id,
                    onToggle: () => setState(() => _openFarmId = _openFarmId == farm.id ? null : farm.id),
                    child: _buildFarmCard(farmService, farm, farms.length, open: _openFarmId == farm.id),
                  ),
              const SizedBox(height: 12),

              // 6. Account & settings, with Log out last.
              const TrText(
                'Account & settings',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              _buildSettingsCard(user),
            ],
          ),
        );
      },
    );
  }

  // --- 2. Profile card -------------------------------------------------------

  Widget _buildProfileCard(Map<String, dynamic> user, List<FarmModel> farms, String phone) {
    final fullName = _displayName(user);
    final username = (user['username'] ?? '').toString().trim();
    final email = (user['email'] ?? '').toString().trim();
    final verified = _isVerified(user);
    final memberSince = _memberSince(user);
    final smallGrey = TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700));

    double totalArea = 0.0;
    for (final f in farms) {
      totalArea += f.size;
    }
    final totalActiveCrops = _activeListings()?.length;

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      elevation: 0,
      child: InkWell(
        // Tapping anywhere on the card also opens Edit profile.
        onTap: () => _showEditCngProfileSheet(context, user),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: AppColors.pale(_lightGreenBg),
                    // Never scaled: the initials must stay inside the circle.
                    child: TrText(
                      _getCngInitials(fullName),
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: _darkGreen,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TrText(
                          fullName,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: AppColors.text,
                          ),
                          // Room for a long name, also with large text.
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        // From is_verified on /api/farmers/me/; hidden when unknown.
                        if (verified != null) ...[
                          const SizedBox(height: 4),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: Icon(
                                  verified ? Icons.verified : Icons.hourglass_top,
                                  size: 16,
                                  color: verified ? _darkGreen : AppColors.ink(Colors.orange.shade800),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: TrText(
                                  verified ? 'Verified farmer' : 'Waiting for verification',
                                  style: TextStyle(
                                    color: verified ? _darkGreen : AppColors.ink(Colors.orange.shade800),
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 4),
                        if (username.isNotEmpty)
                          TrText('@$username', style: smallGrey, maxLines: 1, overflow: TextOverflow.ellipsis)
                        else if (email.isNotEmpty)
                          TrText(email, style: smallGrey, maxLines: 1, overflow: TextOverflow.ellipsis),
                        if (phone.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          TrText(_formatCngPhone(phone), style: smallGrey),
                        ],
                        if (memberSince != null) ...[
                          const SizedBox(height: 2),
                          TrText('Member since $memberSince', style: smallGrey),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _showEditCngProfileSheet(context, user),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const TrText('Edit profile', style: TextStyle(fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primaryGreen,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    minimumSize: const Size(48, 48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const Divider(height: 24),
              // --- 3-COLUMN SUMMARY STRIP ---
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildCngSummaryCol('FARMS', '${farms.length}', Icons.landscape_outlined, _primaryGreen),
                  Container(height: 28, width: 1, color: Colors.grey.shade200),
                  _buildCngSummaryCol('TOTAL AREA', '${totalArea.toStringAsFixed(2)} ha', Icons.square_foot, Colors.blue.shade700),
                  Container(height: 28, width: 1, color: Colors.grey.shade200),
                  _buildCngSummaryCol(
                    'ACTIVE CROPS',
                    totalActiveCrops != null ? '$totalActiveCrops' : '—',
                    Icons.eco_outlined,
                    Colors.orange.shade800,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// One third of the summary strip; large text shrinks the value and wraps
  /// the label instead of overflowing.
  Widget _buildCngSummaryCol(String label, String value, IconData icon, Color color) {
    return Expanded(
      child: Column(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: TrText(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color)),
          ),
          TrText(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  // --- 3. This month ---------------------------------------------------------

  /// A white card like the others on this page.
  BoxDecoration get _cardDecoration => BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      );

  /// Sales and orders of the current month: the same numbers as the Monthly
  /// Sales Report, from the same orders.
  Widget _buildThisMonthCard(FarmerOrdersController controller) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final month = SalesMonth.of(DateTime.now());

        final Widget body;
        if (!controller.loadedOnce && controller.error != null) {
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TrText(
                'Couldn\'t load your sales. ${controller.error}',
                style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.red.shade700)),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: _darkGreen,
                  minimumSize: const Size(48, 48),
                ),
                onPressed: controller.isLoading ? null : controller.reload,
                icon: const Icon(Icons.refresh, size: 18),
                label: const TrText('Try again'),
              ),
            ],
          );
        } else if (!controller.loadedOnce) {
          body = Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(color: _primaryGreen, strokeWidth: 2),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TrText('Loading your sales…', style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.grey.shade700))),
                ),
              ],
            ),
          );
        } else {
          final report = MonthlySalesReport.of(controller.orders, month);
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!report.hasSales)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TrText(
                    'No delivered sales yet this month',
                    style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.grey.shade700)),
                  ),
                ),
              // Wraps to two lines with large text.
              Wrap(
                spacing: 24,
                runSpacing: 8,
                children: [
                  _monthStat('SALES', _peso.format(report.revenue)),
                  _monthStat('ORDERS', '${report.soldOrders}'),
                ],
              ),
              if (controller.hasMore)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: TrText(
                    'Based on the ${controller.orders.length} orders loaded so far.',
                    style: TextStyle(fontSize: 11, color: AppColors.ink(Colors.grey.shade600)),
                  ),
                ),
            ],
          );
        }

        return Container(
          decoration: _cardDecoration,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const TrText(
                          'This month',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        TrText(month.label, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    body,
                  ],
                ),
              ),
              Divider(height: 1, color: Colors.grey.shade200),
              // Figures from the server, any period (capstone ticket 04).
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FarmerAnalyticsScreen())),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Row(
                        children: [
                          Icon(Icons.insights_rounded, size: 20, color: _darkGreen),
                          SizedBox(width: 8),
                          Expanded(
                            child: TrText(
                              'Sales analytics',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _darkGreen),
                            ),
                          ),
                          Icon(Icons.chevron_right, color: _darkGreen),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Divider(height: 1, color: Colors.grey.shade200),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => _openSalesReport(controller),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Row(
                        children: [
                          Icon(Icons.bar_chart_rounded, size: 20, color: _darkGreen),
                          SizedBox(width: 8),
                          Expanded(
                            child: TrText(
                              'View monthly sales report',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _darkGreen),
                            ),
                          ),
                          Icon(Icons.chevron_right, color: _darkGreen),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _monthStat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        TrText(
          label,
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.grey),
        ),
        TrText(
          value,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: _darkGreen),
        ),
      ],
    );
  }

  // --- 4. Finish your profile ------------------------------------------------

  /// What the farmer still has to do. Only things the app really knows are
  /// missing: nothing is listed while farms or listings are still loading.
  List<_ProfileStep> _profileSteps(Map<String, dynamic> user, List<FarmModel> farms, String phone) {
    final farmService = FarmService.instance;
    final steps = <_ProfileStep>[];

    if (farms.isEmpty) {
      if (!farmService.isLoading && farmService.lastError == null) {
        steps.add(_ProfileStep(
          icon: Icons.landscape_outlined,
          title: 'Add your farm',
          hint: 'Buyers want to know where their crops are grown.',
          onTap: _addFarm,
        ));
      }
    } else {
      final unnamed = farms.where((f) => !_hasRealName(f)).firstOrNull;
      if (unnamed != null) {
        steps.add(_ProfileStep(
          icon: Icons.badge_outlined,
          title: 'Name your farm',
          hint: 'A name is easier for buyers to remember than "Farm #${unnamed.id}".',
          onTap: () => _editFarm(unnamed),
        ));
      }
    }

    final active = _activeListings();
    final openCrops = widget.onOpenCrops;
    final publish = widget.onPublishCrop ?? openCrops;
    if (active != null && active.isEmpty && publish != null) {
      steps.add(_ProfileStep(
        icon: Icons.eco_outlined,
        title: 'Publish your first crop',
        hint: 'Buyers can only order crops that you publish.',
        onTap: publish,
      ));
    }

    final noHarvestDate = _cropsWithoutHarvestDate();
    if (noHarvestDate > 0 && openCrops != null) {
      steps.add(_ProfileStep(
        icon: Icons.event_outlined,
        title: 'Add harvest dates',
        hint: noHarvestDate == 1
            ? '1 crop has no harvest date yet.'
            : '$noHarvestDate crops have no harvest date yet.',
        onTap: openCrops,
      ));
    }

    if (phone.isEmpty) {
      steps.add(_ProfileStep(
        icon: Icons.phone_android,
        title: 'Add your mobile number',
        hint: 'Ask the FTH team to add it to your account.',
        onTap: () => _showEditCngProfileSheet(context, user),
      ));
    }
    return steps;
  }

  Widget _buildStepsCard(List<_ProfileStep> steps) {
    return Container(
      decoration: _cardDecoration,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const TrText(
                  'Finish your profile',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.pale(Colors.orange.shade50),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: TrText(
                    steps.length == 1 ? '1 step left' : '${steps.length} steps left',
                    style: TextStyle(
                      color: AppColors.ink(Colors.orange.shade800),
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final step in steps)
            _buildRow(
              icon: step.icon,
              title: step.title,
              subtitle: step.hint,
              onTap: step.onTap,
            ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  // --- 5. My farms -----------------------------------------------------------

  Widget _buildFarmsHeader(int farmCount) {
    // With large text the button moves under the title instead of cutting it.
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Flexible(
              child: TrText(
                'My Farms',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.pale(_lightGreenBg),
                borderRadius: BorderRadius.circular(20),
              ),
              child: TrText(
                '$farmCount',
                style: const TextStyle(
                  color: _darkGreen,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
        ElevatedButton.icon(
          onPressed: _addFarm,
          icon: const Icon(Icons.add, size: 18),
          label: const TrText('Add Farm'),
          style: ElevatedButton.styleFrom(
            backgroundColor: _primaryGreen,
            foregroundColor: Colors.white,
            minimumSize: const Size(48, 48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ],
    );
  }

  /// Closed: name, status, place, size and number of crops. Open: the full
  /// address, the crops and the buttons.
  Widget _buildFarmCard(FarmService farmService, FarmModel farm, int farmCount, {required bool open}) {
    final isSelected = farmService.selectedFarmId == farm.id;
    final isActiveStatus = farm.status.toLowerCase() == 'active';
    final farmListings = _activeListings(farmId: farm.id);
    final title = _farmTitle(farm);
    final shortLocation = _shortLocation(farm.address);
    final fullAddress = farm.address.formattedAddress;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSelected ? _primaryGreen : Colors.grey.shade200,
          width: isSelected ? 2.0 : 1.0,
        ),
        boxShadow: isSelected
            ? [
                BoxShadow(
                  color: _primaryGreen.withValues(alpha: 0.12),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ]
            : [],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                // The id is only shown next to a real name ("Farm #34" already says it).
                child: Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TrText(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    if (_hasRealName(farm))
                      TrText(
                        'ID #${farm.id}',
                        style: TextStyle(fontSize: 11, color: AppColors.ink(Colors.grey.shade600)),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isActiveStatus ? _lightGreenBg : AppColors.pale(Colors.orange.shade50),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: TrText(
                  farm.status,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isActiveStatus ? _darkGreen : AppColors.ink(Colors.orange.shade800),
                  ),
                ),
              ),
              DropArrow(open: open, color: _darkGreen),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(Icons.location_on_outlined, size: 17, color: _darkGreen),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TrText(
                      shortLocation.isNotEmpty ? shortLocation : fullAddress,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink(Colors.grey.shade800)),
                    ),
                    if (open && shortLocation.isNotEmpty && fullAddress != shortLocation) ...[
                      const SizedBox(height: 2),
                      TrText(
                        fullAddress,
                        style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _tag(Icons.square_foot, farm.formattedSize),
              _tag(
                Icons.eco_outlined,
                farmListings == null
                    ? 'Crops loading…'
                    : farmListings.length == 1
                        ? '1 active crop'
                        : '${farmListings.length} active crops',
              ),
            ],
          ),
          if (open) ...[
          if (farmListings != null && farmListings.isNotEmpty) ...[
            const SizedBox(height: 8),
            _buildFarmCrops(farmListings),
          ],
          const Divider(height: 20),
          // Wraps to more lines with large text.
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              if (isSelected) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: _primaryGreen,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle, color: Colors.white, size: 14),
                      SizedBox(width: 4),
                      Flexible(
                        child: TrText(
                          'Shown on Home',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: _darkGreen,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () {
                    farmService.selectFarm(null);
                    _showMessage('Home now shows listings from all your farms.');
                  },
                  child: const TrText('Show all farms'),
                ),
              ]
              // With one farm there is nothing to choose between.
              else if (farmCount > 1)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: _darkGreen,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () {
                    // The dashboard listens to FarmService and filters Home.
                    farmService.selectFarm(farm);
                    _showMessage('Home now shows listings from $title.');
                  },
                  icon: const Icon(Icons.check_circle_outline, size: 18),
                  label: const TrText('Show only this farm on Home'),
                ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _darkGreen,
                  side: const BorderSide(color: _primaryGreen),
                  minimumSize: const Size(48, 48),
                ),
                onPressed: () => _editFarm(farm),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const TrText('Edit'),
              ),
            ],
          ),
          ],
        ],
      ),
    );
  }

  /// A small grey tag, e.g. "1.50 ha".
  Widget _tag(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.pale(Colors.grey.shade100),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: AppColors.ink(Colors.grey.shade700)),
          const SizedBox(width: 4),
          Flexible(
            child: TrText(
              text,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.ink(Colors.grey.shade800)),
            ),
          ),
        ],
      ),
    );
  }

  /// The crops this farm sells now, e.g. "🧅 Onion   🌽 Corn". Each crop name
  /// is shown once, and at most [maxShown] of them.
  Widget _buildFarmCrops(List<FarmerListingModel> listings) {
    const maxShown = 6;
    final byName = <String, FarmerListingModel>{};
    for (final l in listings) {
      final name = l.cropName.trim().isNotEmpty ? l.cropName.trim() : l.title.trim();
      if (name.isEmpty) continue;
      byName.putIfAbsent(name.toLowerCase(), () => l);
    }
    if (byName.isEmpty) return const SizedBox.shrink();

    final shown = byName.values.take(maxShown).toList();
    final hidden = byName.length - shown.length;
    const style = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _darkGreen);

    Widget chip(String text) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.pale(_lightGreenBg),
            borderRadius: BorderRadius.circular(20),
          ),
          child: TrText(text, style: style),
        );

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final l in shown)
          chip(context.cropName('${l.cropEmoji} ${l.cropName.trim().isNotEmpty ? l.cropName.trim() : l.title.trim()}')),
        if (hidden > 0) chip('+$hidden more'),
      ],
    );
  }

  // --- 6. Account & settings -------------------------------------------------

  Widget _buildSettingsCard(Map<String, dynamic> user) {
    final languageCode = context.watch<LocaleProvider>().locale.languageCode;
    final fontSize = context.watch<SettingsProvider>().fontSizeOption;
    final divider = Divider(height: 1, indent: 64, color: Colors.grey.shade200);

    return Container(
      decoration: _cardDecoration,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _buildRow(
            icon: Icons.person_outline,
            title: 'Edit profile',
            onTap: () => _showEditCngProfileSheet(context, user),
          ),
          divider,
          _buildRow(
            icon: Icons.lock_outline,
            title: 'Change password',
            onTap: () => _changePassword(user),
          ),
          divider,
          _buildRow(
            icon: Icons.phone_android_outlined,
            title: 'Change phone number',
            onTap: _changePhone,
          ),
          divider,
          _buildRow(
            icon: Icons.sms_outlined,
            title: 'Text messages and alerts',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SmsSettingsScreen())),
          ),
          divider,
          _buildRow(
            icon: Icons.eco_outlined,
            title: 'Request a new crop',
            subtitle: 'Can\'t find your crop in the list? Ask Staff to add it.',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CropProposalsScreen())),
          ),
          divider,
          _buildRow(
            icon: Icons.star_outline_rounded,
            title: 'Ratings',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyRatingsScreen())),
          ),
          divider,
          _buildRow(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Payouts & GCash number',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const PayoutsScreen(role: PayoutRole.farmer, accent: _darkGreen, light: Color(0xFFE8F5E9)),
              ),
            ),
          ),
          divider,
          _buildRow(
            icon: Icons.language,
            title: 'Language',
            value: _languageNames[languageCode] ?? languageCode,
            onTap: _pickLanguage,
          ),
          divider,
          // Automatic thank-you message to the buyer for every new order.
          ListenableBuilder(
            listenable: FarmerOrderAutoReply.instance,
            builder: (context, _) => SwitchListTile(
              value: FarmerOrderAutoReply.instance.enabled,
              onChanged: (on) => FarmerOrderAutoReply.instance.setEnabled(on),
              activeThumbColor: _darkGreen,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
              secondary: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: AppColors.pale(_lightGreenBg), borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.mark_chat_read_outlined, color: _darkGreen, size: 20),
              ),
              title: TrText(
                'Auto-reply to new orders',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.text),
              ),
              subtitle: const TrText(
                'Thank each buyer in chat when they order',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ),
          divider,
          _buildRow(
            icon: Icons.accessibility_new,
            title: 'Font size & accessibility',
            value: fontSize.label,
            onTap: _openSettings,
          ),
          divider,
          _buildRow(
            icon: Icons.help_outline,
            title: 'Help',
            onTap: () => showHelpCenter(context, GuideRole.farmer),
          ),
          divider,
          _buildRow(
            icon: Icons.logout,
            title: 'Log out',
            onTap: widget.onLogout,
            isLogout: true,
          ),
        ],
      ),
    );
  }

  /// One tappable row of a card: icon in a small square, title, an optional
  /// [subtitle] under it, an optional current [value] on the right, chevron.
  /// With large text the value moves under the title instead of overflowing.
  Widget _buildRow({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    String? subtitle,
    String? value,
    bool isLogout = false,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isLogout ? Colors.red.shade50 : AppColors.pale(_lightGreenBg),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: isLogout ? Colors.red : _darkGreen, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Full width, so the value sits at the right edge.
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 2,
                          children: [
                            TrText(
                              title,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: isLogout ? Colors.red : AppColors.text,
                              ),
                            ),
                            if (value != null)
                              TrText(value, style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.grey.shade700))),
                          ],
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        TrText(subtitle, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700))),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, color: isLogout ? Colors.red.shade200 : Colors.grey),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
