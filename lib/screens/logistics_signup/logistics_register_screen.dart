import 'dart:io';
import '../../widgets/phone_taken_notice.dart';
import '../../services/phone_check.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../localization/app_phrases.dart';
import '../../services/region3_address_service.dart';
import '../../services/registration_service.dart';
import '../../utils/age_validator.dart';
import '../../widgets/birthdate_picker.dart';
import '../../utils/password_validator.dart';
import '../../widgets/document_source_picker.dart';
import '../../widgets/password_strength_indicator.dart';
import '../../widgets/region3_address_form.dart';
import '../../widgets/sign_up_back_guard.dart';
import '../bulk_buyer_signup/buyer_mailbox_verification_screen.dart';
import '../../widgets/help_sheet.dart';
import '../../widgets/signup_style.dart';
import '../../utils/capitalize_input.dart';

/// Logistics (Mover Manager) sign-up on the v2 API
/// (POST /api/movers/v2/register/upload-urls/, then v2/register/):
///
/// 1. You: name, birth date, mobile number, username and password.
/// 2. Company: name, phone and email; an individual operator uses their own.
/// 3. Addresses: yours and the company's, from the Region III list, each
///    sent with a map pin inside the barangay.
/// 4. First vehicle: model, plate, weight and volume capacity, refrigerated.
/// 5. The 7 documents the server requires, then Submit.
///
/// After sending, the FTH team reviews the application and mails a
/// verification code, entered on the next screen.
class LogisticsRegisterScreen extends StatefulWidget {
  const LogisticsRegisterScreen({super.key});

  @override
  State<LogisticsRegisterScreen> createState() => _LogisticsRegisterScreenState();
}

/// One of the 7 documents: the server's doc_type and what the user sees.
class LogisticsDoc {
  final String type;
  final String label;
  final String hint;
  const LogisticsDoc(this.type, this.label, this.hint);
}

/// The documents of the logistics sign-up and reapply screens.
class LogisticsDocs {
  LogisticsDocs._();

  /// Same order as [RegistrationService.moverDocumentTypes].
  static const List<LogisticsDoc> all = [
    LogisticsDoc('ltfrb_franchise_for_trucking', 'LTFRB franchise (trucking)', 'Certificate of public convenience for trucking'),
    LogisticsDoc('vehicle_photo', 'Vehicle photo', 'The whole truck, plate visible'),
    LogisticsDoc('vehicle_driver_license', 'Driver\'s license', 'Front of the license'),
    LogisticsDoc('national_id', 'National ID', 'Your government-issued ID'),
    LogisticsDoc('official_receipt', 'Official Receipt (OR)', 'Of the vehicle\'s registration'),
    LogisticsDoc('certificate_of_registration', 'Certificate of Registration (CR)', 'Of the vehicle'),
    LogisticsDoc('nbi_clearance', 'NBI clearance', 'Still valid'),
  ];
}

class _LogisticsRegisterScreenState extends State<LogisticsRegisterScreen> {
  static const Color _blue = Color(0xFF0277BD);
  static const Color _lightBlue = Color(0xFFE1F5FE);
  static const int _steps = 5;

  static const List<LogisticsDoc> docs = LogisticsDocs.all;

  final _formKey = GlobalKey<FormState>();
  int _step = 1;
  bool _submitting = false;
  String? _error;

  // Step 1
  final _first = TextEditingController();
  final _middle = TextEditingController();
  final _last = TextEditingController();
  final _dob = TextEditingController();
  final _phone = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _hidePassword = true;

  // Step 2
  bool _isCompany = true;
  final _companyName = TextEditingController();
  final _companyPhone = TextEditingController();
  final _email = TextEditingController();

  // Step 3
  final _home = Region3AddressForm();
  final _companyAddress = Region3AddressForm();
  bool _sameAddress = true;
  Region3Catalogue? _catalogue;
  String? _catalogueError;

  // Step 4
  final _vehicleModel = TextEditingController();
  final _plate = TextEditingController();
  final _maxKg = TextEditingController();
  final _maxM3 = TextEditingController();
  bool _refrigerated = false;

  // Step 5: one file per entry of [docs].
  final List<String?> _docPaths = List<String?>.filled(docs.length, null);

  /// A register request timed out after reaching the server, so a later
  /// "username already in use" is most likely this same application.
  bool _mayHaveRegistered = false;

  @override
  void initState() {
    super.initState();
    _loadCatalogue();
  }

  Future<void> _loadCatalogue() async {
    setState(() => _catalogueError = null);
    try {
      final c = await Region3AddressService.load();
      if (mounted) setState(() => _catalogue = c);
    } catch (e) {
      debugPrint('Region III address list failed to load: $e');
      if (mounted) setState(() => _catalogueError = 'Could not load the address list. Check your connection and try again.');
    }
  }

  @override
  void dispose() {
    for (final c in [
      _first, _middle, _last, _dob, _phone, _username, _password, _confirm,
      _companyName, _companyPhone, _email, _vehicleModel, _plate, _maxKg, _maxM3,
    ]) {
      c.dispose();
    }
    _home.dispose();
    _companyAddress.dispose();
    super.dispose();
  }

  // --- Navigation --------------------------------------------------------

  bool _hasTypedSomething() =>
      [_first, _last, _phone, _username, _password, _companyName, _email, _vehicleModel, _plate]
          .any((c) => c.text.trim().isNotEmpty) ||
      _docPaths.any((p) => p != null);

  /// Back on steps 2–5 goes one step back (everything typed stays).
  bool _goBack() {
    if (_step <= 1) return false;
    setState(() {
      _step--;
      _error = null;
    });
    return true;
  }

  bool _checkStep() {
    setState(() => _error = null);
    if (_step == 3 && _catalogue == null) {
      setState(() => _error = _catalogueError ?? 'The address list is still loading. Please wait a moment.');
      return false;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return false;
    if (_step == 3) {
      final forms = [_home, if (_isCompany && !_sameAddress) _companyAddress];
      final unpinned = [for (final f in forms) if (f.barangay != null && f.pin == null) f.barangay!.name];
      if (unpinned.isNotEmpty) {
        setState(() => _error = context.trf(
              'The app has no map point for {places} yet, so the server would reject this address. Please update the app.',
              {'places': unpinned.join(', ')},
            ));
        return false;
      }
    }
    return true;
  }

  bool _checkingPhone = false;

  /// The first step also asks the server whether the number already has an
  /// account. When that can't be checked, the sign-up goes on.
  Future<void> _next() async {
    if (!_checkStep()) return;
    if (_step == 1) {
      FocusScope.of(context).unfocus();
      final phone = _phone.text;
      setState(() => _checkingPhone = true);
      final used = await PhoneCheck.isUsed('Mover_Manager', phone);
      if (!mounted) return;
      setState(() => _checkingPhone = false);
      // Everything is checked again: a box may have been changed meanwhile.
      if (!_checkStep() || used == true || _phone.text != phone) return;
    }
    setState(() => _step++);
  }

  // --- Values sent ---------------------------------------------------------

  String get _fullName => [_first.text.trim(), _middle.text.trim(), _last.text.trim()].where((s) => s.isNotEmpty).join(' ');

  /// +639XXXXXXXXX when it is a PH mobile number, else as typed.
  static String _mobile(String text) {
    final variants = RegistrationService.phMobileVariants(text);
    return variants.isEmpty ? text.trim() : variants.first;
  }

  static String _decimal(String text) => double.parse(text.trim().replaceAll(',', '')).toStringAsFixed(2);

  Map<String, dynamic>? _payload() {
    final personal = _home.toPayload();
    final company = (!_isCompany || _sameAddress) ? personal : _companyAddress.toPayload();
    if (personal == null || company == null) return null;
    final mobile = _mobile(_phone.text);
    return {
      'username': _username.text.trim(),
      'password': _password.text,
      'password_confirm': _confirm.text,
      'first_name': _first.text.trim(),
      'middle_name': _middle.text.trim(),
      'last_name': _last.text.trim(),
      'date_of_birth': _dob.text.trim(),
      'phone_number': mobile,
      // An individual operator is their own company.
      'company_name': _isCompany ? _companyName.text.trim() : _fullName,
      'company_phone': _isCompany ? _companyPhone.text.trim() : mobile,
      'company_email': _email.text.trim(),
      'personal_address': personal,
      'company_address': company,
      'vehicle': {
        'model': _vehicleModel.text.trim(),
        'plate_number': _plate.text.trim().toUpperCase(),
        'max_weight_capacity_kg': _decimal(_maxKg.text),
        'max_volume_capacity_m3': _decimal(_maxM3.text),
        // "Other" is the only body type the server has.
        'body_type': 'Other',
        'is_refrigerated': _refrigerated,
      },
      'document_paths': _docPaths,
      'document_types': [for (final d in docs) d.type],
    };
  }

  Future<void> _submit() async {
    final missing = [for (int i = 0; i < docs.length; i++) if (_docPaths[i] == null) context.tr(docs[i].label)];
    if (missing.isNotEmpty) {
      setState(() => _error = context.trf('Add a photo of: {docs}.', {'docs': missing.join(', ')}));
      return;
    }
    final payload = _payload();
    if (payload == null) {
      setState(() => _error = 'Go back to the addresses and choose the province, city and barangay.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final ok = await RegistrationService.submitRegistration(role: 'Mover_Manager', data: payload);
    if (!mounted) return;
    setState(() => _submitting = false);

    void openVerification() {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => BuyerMailboxVerificationScreen(
            phoneNumber: payload['phone_number'] as String,
            email: _email.text.trim(),
            username: _username.text.trim(),
            password: _password.text,
            forLogistics: true,
          ),
        ),
      );
    }

    if (ok) {
      openVerification();
      return;
    }
    if (RegistrationService.lastRegisterTimedOut) _mayHaveRegistered = true;
    final error = RegistrationService.lastError;
    final phoneTaken = RegistrationService.isPhoneTaken(error);
    if (_mayHaveRegistered && (phoneTaken || RegistrationService.isUsernameTaken(error))) {
      final goOn = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const TrText('You may already be registered'),
          content: const TrText(
            'Your last attempt took too long, but the server probably saved it: this username is now taken. '
            'Continue to verification with this account, or go back and choose a different username if this is not yours.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Change username')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: _blue, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: const TrText('Continue to verification'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (goOn == true) {
        openVerification();
        return;
      }
    }
    if (phoneTaken) {
      // Straight to the number, with the reason under it.
      PhoneCheck.markUsed(_phone.text);
      setState(() => _step = 1);
      return;
    }
    setState(() => _error = error ?? 'Registration failed. Please check your information and try again.');
  }

  // --- Pickers -------------------------------------------------------------

  Future<void> _pickDob() async {
    final picked = await showBirthdatePicker(context, current: _dob.text, accent: _blue);
    if (picked != null) setState(() => _dob.text = AgeValidator.format(picked));
  }

  Future<void> _pickDoc(int i) async {
    final picked = await DocumentSourcePicker.pick(context, title: context.tr(docs[i].label), accentColor: _blue);
    if (picked == null || !mounted) return;
    setState(() {
      _docPaths[i] = picked.path;
      _error = null;
    });
  }

  // --- UI --------------------------------------------------------------------

  /// The box of a field (the label goes above it: [SignUpLabeled]). [icon]
  /// is kept in the calls but not shown: one sign-up look for every role.
  InputDecoration _decoration(String label, IconData icon, {String? hint, Widget? suffix}) =>
      SignUpStyle.decoration(accent: _blue, hint: hint == null ? null : context.tr(hint), suffix: suffix);

  Widget _field(
    TextEditingController c,
    String label,
    IconData icon, {
    String? hint,
    bool optional = false,
    TextInputType? keyboard,
    TextCapitalization caps = TextCapitalization.none,
    String? Function(String)? check,
    bool obscure = false,
    Widget? suffix,
    ValueChanged<String>? onChanged,
    List<TextInputFormatter>? formatters,
  }) {
    return SignUpLabeled(
      label: label,
      child: TextFormField(
        controller: c,
        inputFormatters: formatters ??
            switch (caps) {
              TextCapitalization.words => [CapitalizeInput.words],
              TextCapitalization.characters => [CapitalizeInput.capitals],
              _ => null,
            },
        // A field with a rule says what's wrong while typing.
        autovalidateMode: check == null ? AutovalidateMode.disabled : AutovalidateMode.onUserInteraction,
        keyboardType: keyboard,
        textCapitalization: caps,
        obscureText: obscure,
        onChanged: onChanged,
        decoration: _decoration(label, icon, hint: hint, suffix: suffix),
        validator: (v) {
          final text = (v ?? '').trim();
          if (text.isEmpty) return optional ? null : context.tr('Required');
          final problem = check?.call(text);
          return problem == null ? null : context.tr(problem);
        },
      ),
    );
  }

  Widget _title(String title, String subtitle) => SignUpTitle(title, subtitle);

  static String? _checkEmail(String v) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v) ? null : 'Enter a valid email address.';

  static String? _checkMobile(String v) => SignUpStyle.checkMobile(v);

  static String? _checkOwnMobile(String v) =>
      SignUpStyle.checkMobile(v) ?? (PhoneCheck.isKnownUsed(v) ? PhoneCheck.takenMessage : null);

  static String? _checkAmount(String v) {
    final n = double.tryParse(v.replaceAll(',', ''));
    if (n == null || n < 0.01) return 'Enter a number above 0.';
    if (n >= 100000000) return 'That number is too large.';
    return null;
  }

  List<Widget> _stepYou() => [
        _title('About you', 'The person who manages the logistics account.'),
        _field(_first, 'First name', Icons.person_outline, hint: 'e.g. Juan', caps: TextCapitalization.words),
        _field(_middle, 'Middle name (optional)', Icons.person_outline, hint: 'e.g. Santos', optional: true, caps: TextCapitalization.words),
        _field(_last, 'Last name', Icons.person_outline, hint: 'e.g. Dela Cruz', caps: TextCapitalization.words),
        SignUpLabeled(
          label: 'Date of birth',
          child: TextFormField(
            controller: _dob,
            readOnly: true,
            onTap: _pickDob,
            decoration: _decoration('Date of birth', Icons.cake_outlined, hint: 'Choose your birthday', suffix: const Icon(Icons.calendar_month_outlined)),
            validator: (v) {
              final problem = AgeValidator.validate(v, requiredMessage: 'Required');
              return problem == null ? null : context.tr(problem);
            },
          ),
        ),
        _field(_phone, 'Mobile number', Icons.phone_android, keyboard: TextInputType.phone, hint: 'e.g. 09171234567', check: _checkOwnMobile, formatters: SignUpStyle.mobileDigits),
        PhoneTakenNotice(controller: _phone),
        _field(_username, 'Username', Icons.alternate_email, hint: 'e.g. juan_trucking', check: (v) => v.contains(' ') ? 'No spaces in the username.' : null),
        SignUpLabeled(
          label: 'Password',
          bottom: 4,
          child: TextFormField(
            controller: _password,
            obscureText: _hidePassword,
            onChanged: (_) => setState(() {}),
            decoration: _decoration(
              'Password',
              Icons.lock_outline,
              hint: 'Create a password',
              suffix: IconButton(
                icon: Icon(_hidePassword ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _hidePassword = !_hidePassword),
              ),
            ),
            validator: (v) {
              final problem = PasswordValidator.validatePasswordString(v);
              return problem == null ? null : context.tr(problem);
            },
          ),
        ),
        PasswordStrengthIndicator(password: _password.text),
        const SizedBox(height: 14),
        SignUpLabeled(
          label: 'Confirm password',
          child: TextFormField(
            controller: _confirm,
            obscureText: _hidePassword,
            decoration: _decoration('Confirm password', Icons.lock_outline, hint: 'Type the password again'),
            validator: (v) => v != _password.text ? context.tr('The passwords do not match.') : null,
          ),
        ),
      ];

  Widget _choice(String label, IconData icon, bool selected, VoidCallback onTap) => Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
            decoration: BoxDecoration(
              color: selected ? _blue : AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: selected ? _blue : AppColors.edge),
            ),
            child: Column(
              children: [
                Icon(icon, color: selected ? Colors.white : _blue),
                const SizedBox(height: 6),
                TrText(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.bold, color: selected ? Colors.white : AppColors.text),
                ),
              ],
            ),
          ),
        ),
      );

  List<Widget> _stepCompany() => [
        _title('Your business', 'A trucking company, or yourself as an individual operator.'),
        Row(
          children: [
            _choice('Company', Icons.business_outlined, _isCompany, () => setState(() => _isCompany = true)),
            const SizedBox(width: 10),
            _choice('Individual operator', Icons.person_pin_outlined, !_isCompany, () => setState(() => _isCompany = false)),
          ],
        ),
        const SizedBox(height: 18),
        if (_isCompany) ...[
          _field(_companyName, 'Company name', Icons.business_outlined, hint: 'e.g. Pampanga Haulers', caps: TextCapitalization.words),
          _field(_companyPhone, 'Company phone', Icons.phone_outlined, hint: 'e.g. 09171234567', keyboard: TextInputType.phone, check: _checkMobile, formatters: SignUpStyle.mobileDigits),
          _field(_email, 'Company email', Icons.email_outlined, hint: 'e.g. dispatch@company.ph', keyboard: TextInputType.emailAddress, check: _checkEmail),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(color: AppColors.pale(_lightBlue), borderRadius: BorderRadius.circular(14)),
            child: const TrText(
              'Your name and mobile number are used as the business name and phone, and your address as the business address.',
              style: TextStyle(fontSize: 13, color: _blue),
            ),
          ),
          _field(_email, 'Email', Icons.email_outlined, hint: 'e.g. juan@gmail.com', keyboard: TextInputType.emailAddress, check: _checkEmail),
        ],
      ];

  List<Widget> _stepAddresses() {
    final catalogue = _catalogue;
    if (catalogue == null) {
      return [
        _title('Addresses', 'Pick from the Region III list.'),
        if (_catalogueError == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator(color: _blue)),
          )
        else ...[
          TrText(_catalogueError!, style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _loadCatalogue,
            icon: const Icon(Icons.refresh, color: _blue),
            label: const TrText('Try again', style: TextStyle(color: _blue)),
          ),
        ],
      ];
    }
    return [
      _title('Addresses', 'Pick from the Region III list. Deliveries are priced from the map point of each barangay.'),
      TrText('Your address', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textMuted, letterSpacing: 0.8)),
      const SizedBox(height: 10),
      Region3AddressFields(form: _home, catalogue: catalogue, accent: _blue, onChanged: () => setState(() {})),
      if (_isCompany) ...[
        SwitchListTile(
          value: _sameAddress,
          onChanged: (v) => setState(() => _sameAddress = v),
          activeThumbColor: _blue,
          contentPadding: EdgeInsets.zero,
          title: const TrText('The company is at the same address'),
        ),
        if (!_sameAddress) ...[
          const SizedBox(height: 8),
          TrText('Company address', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textMuted, letterSpacing: 0.8)),
          const SizedBox(height: 10),
          Region3AddressFields(form: _companyAddress, catalogue: catalogue, accent: _blue, onChanged: () => setState(() {})),
        ],
      ],
    ];
  }

  List<Widget> _stepVehicle() => [
        _title('Your first vehicle', 'You can add more vehicles and your drivers after you are approved.'),
        _field(_vehicleModel, 'Brand and model', Icons.local_shipping_outlined, hint: 'e.g. Isuzu Elf', caps: TextCapitalization.words),
        _field(_plate, 'Plate number', Icons.pin_outlined, hint: 'e.g. ABC 1234', caps: TextCapitalization.characters),
        _field(_maxKg, 'Maximum load (kg)', Icons.scale_outlined,
            hint: 'e.g. 3000',
            keyboard: const TextInputType.numberWithOptions(decimal: true), check: _checkAmount),
        _field(_maxM3, 'Cargo space (cubic meters)', Icons.view_in_ar_outlined,
            hint: 'Length × width × height of the cargo area',
            keyboard: const TextInputType.numberWithOptions(decimal: true), check: _checkAmount),
        SwitchListTile(
          value: _refrigerated,
          onChanged: (v) => setState(() => _refrigerated = v),
          activeThumbColor: _blue,
          contentPadding: EdgeInsets.zero,
          title: const TrText('Refrigerated'),
          subtitle: const TrText('The cargo area keeps produce cold.'),
        ),
      ];

  List<Widget> _stepDocuments() => [
        _title('Documents', 'Clear photos of all 7. The FTH team checks them before your account is approved.'),
        for (int i = 0; i < docs.length; i++)
          Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: _docPaths[i] != null ? _blue : AppColors.edge, width: _docPaths[i] != null ? 2 : 1),
            ),
            child: ListTile(
              onTap: _submitting ? null : () => _pickDoc(i),
              leading: _docPaths[i] == null
                  ? CircleAvatar(backgroundColor: AppColors.pale(_lightBlue), child: Icon(Icons.add_a_photo_outlined, color: _blue))
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: kIsWeb
                            ? Image.network(_docPaths[i]!, fit: BoxFit.cover)
                            : Image.file(File(_docPaths[i]!), fit: BoxFit.cover),
                      ),
                    ),
              title: TrText(docs[i].label, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: TrText(_docPaths[i] == null ? docs[i].hint : 'Added. Tap to change.'),
              trailing: Icon(
                _docPaths[i] == null ? Icons.chevron_right : Icons.check_circle,
                color: _docPaths[i] == null ? AppColors.grey : Colors.green,
              ),
            ),
          ),
      ];

  @override
  Widget build(BuildContext context) {
    final body = switch (_step) {
      1 => _stepYou(),
      2 => _stepCompany(),
      3 => _stepAddresses(),
      4 => _stepVehicle(),
      _ => _stepDocuments(),
    };
    return SignUpBackGuard(
      busy: _submitting,
      onBack: _goBack,
      hasUnsavedInput: _hasTypedSomething,
      title: SignUpBackGuard.leaveSignUpTitle,
      message: SignUpBackGuard.leaveSignUpMessage,
      leaveLabel: 'Leave',
      color: _blue,
      child: Scaffold(
        backgroundColor: AppColors.page,
        appBar: signUpAppBar(
          context,
          accent: _blue,
          role: 'Logistics',
          step: _step,
          total: _steps,
          onBack: () {
            if (!_submitting) Navigator.maybePop(context);
          },
          onHelp: () => showHelpSheet(context, topic: _step == _steps ? 'documents' : 'signup', forLogistics: true),
        ),
        body: SafeArea(
          child: Form(
            key: _formKey,
            // A Column (not a lazy list), so every field of the step is built
            // and checked by the form.
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SignUpStepBar(step: _step, total: _steps, accent: _blue),
                ...body,
                if (_error != null)
                  Container(
                    margin: const EdgeInsets.only(top: 6, bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.pale(Colors.red.shade50), borderRadius: BorderRadius.circular(14)),
                    child: TrText(_error!, style: TextStyle(color: AppColors.ink(Colors.red.shade800))),
                  ),
                const SizedBox(height: 10),
                ElevatedButton(
                  onPressed: _submitting || _checkingPhone ? null : (_step < _steps ? _next : _submit),
                  style: SignUpStyle.button(_blue),
                  child: _submitting
                      ? const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
                            SizedBox(width: 12),
                            TrText('Uploading documents…'),
                          ],
                        )
                      : _checkingPhone
                          ? const CheckingNumber(color: _blue)
                          : TrText(
                          _step < _steps ? 'Continue' : 'Submit application',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                ),
                if (_step > 1)
                  TextButton(
                    onPressed: _submitting ? null : _goBack,
                    child: const TrText('Back', style: TextStyle(color: AppColors.grey)),
                  ),
              ],
            ),
            ),
          ),
        ),
      ),
    );
  }
}
