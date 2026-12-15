import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../localization/app_localizations.dart';
import '../services/api_constants.dart';
import '../services/region3_address_service.dart';
import '../services/registration_service.dart';
import '../utils/password_validator.dart';
import '../widgets/help_sheet.dart';
import '../widgets/password_strength_indicator.dart';
import '../widgets/sign_up_back_guard.dart';
import 'bulk_buyer_signup/buyer_mailbox_verification_screen.dart';

class BuyerRegisterScreen extends StatefulWidget {
  const BuyerRegisterScreen({super.key});

  @override
  State<BuyerRegisterScreen> createState() => _BuyerRegisterScreenState();
}

class _BuyerRegisterScreenState extends State<BuyerRegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  int _currentStep = 1; // 1 to 4 steps

  // Primary Theme Color (#F57C00 orange) matching Farmer Registration design system
  static const Color primaryOrange = Color(0xFFF57C00);

  // --- STEP 1: BUSINESS & PERSONAL INFO CONTROLLERS ---
  final _businessNameController = TextEditingController();
  final _firstNameController = TextEditingController();
  final _middleNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  static const String _defaultDob = '1998-05-24';
  final _dobController = TextEditingController(text: _defaultDob);
  String _businessType = 'Wholesaler';

  // --- STEP 2: CREDENTIALS CONTROLLERS ---
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  // --- STEP 3: LOCATION ---
  // Choices come from the backend's own Region III list, so the names always
  // pass its address check. No map pin is needed.
  final _countryController = TextEditingController(text: 'Philippines');
  final _regionController = TextEditingController(text: 'Region III (Central Luzon)');
  final _home = _AddressForm();
  final _business = _AddressForm(); // used when it differs from the home address
  bool _sameAsPersonalAddress = true;
  Region3Catalogue? _catalogue;
  bool _loadingCatalogue = true;
  String? _catalogueError;

  // --- STEP 4: VERIFICATION DOCUMENTS (2x2 GRID) ---
  final ImagePicker _picker = ImagePicker();
  final List<String?> _uploadedDocPaths = [null, null, null, null];
  final List<String?> _uploadedDocNames = [null, null, null, null];

  final List<Map<String, String>> _documentTypes = [
    {
      'label': 'Birth certificate',
      'type': 'birth_certificate',
      'defaultName': 'Birth_Certificate.jpg',
    },
    {
      'label': 'Business utility bill',
      'type': 'business_utility_bill',
      'defaultName': 'Business_Utility_Bill.jpg',
    },
    {
      'label': 'Business permit',
      'type': 'business_permit',
      'defaultName': 'Business_Permit.jpg',
    },
    {
      'label': 'National ID',
      'type': 'national_id',
      'defaultName': 'National_ID.jpg',
    },
  ];

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isSubmitting = false;
  String? _errorMessage;

  final List<String> _businessTypeOptions = [
    'Wholesaler',
    'Retailer / Supermarket',
    'Food Processor',
    'Hotel / Restaurant / Catering (HORECA)',
    'Exporter',
    'Institutional Buyer',
  ];

  @override
  void initState() {
    super.initState();
    _loadCatalogue(); // ready by the time the buyer reaches step 3
  }

  Future<void> _loadCatalogue() async {
    try {
      final catalogue = await Region3AddressService.load();
      if (!mounted) return;
      setState(() {
        _catalogue = catalogue;
        _loadingCatalogue = false;
        if (_errorMessage == _stillLoadingMessage) _errorMessage = null;
      });
    } catch (e) {
      debugPrint('Region III address list failed to load: $e');
      if (!mounted) return;
      setState(() {
        _catalogueError = 'Could not load the address list. Check your connection and try again.';
        _loadingCatalogue = false;
        // The "still loading" banner would contradict the error shown below.
        if (_errorMessage == _stillLoadingMessage) _errorMessage = null;
      });
    }
  }

  void _retryCatalogue() {
    setState(() {
      _loadingCatalogue = true;
      _catalogueError = null;
      _errorMessage = null;
    });
    _loadCatalogue();
  }

  void _chooseCity(_AddressForm form, Region3City city) {
    setState(() => form.chooseCity(city, _catalogue?.postalCodeFor(city)));
  }

  Future<void> _selectDateOfBirth() async {
    final now = DateTime.now();
    final initialDate = DateTime.tryParse(_dobController.text) ?? DateTime(1998, 5, 24);
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(1940, 1, 1),
      lastDate: DateTime(now.year - 18, now.month, now.day),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: primaryOrange,
              onPrimary: Colors.white,
              onSurface: Colors.black87,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      final formatted = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      setState(() {
        _dobController.text = formatted;
      });
    }
  }

  /// True (and shows a message) when a document photo is over the server's
  /// 10 MB limit.
  Future<bool> _isTooLarge(XFile image) async {
    final fileLength = await image.length();
    if (fileLength <= 10 * 1024 * 1024) return false;
    if (mounted) {
      setState(() => _errorMessage = 'File size exceeds maximum allowed size of 10 MB.');
    }
    return true;
  }

  Future<void> _pickDocumentImage(int index) async {
    // Photos are made smaller right away (about 0.3-1 MB instead of
    // 3-10 MB) so all four upload on slow mobile data. 1600 px keeps the
    // words on a permit or ID easy to read.
    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (image != null) {
        if (await _isTooLarge(image)) return;
        if (!mounted) return;

        setState(() {
          _uploadedDocPaths[index] = image.path;
          _uploadedDocNames[index] = image.name.isNotEmpty ? image.name : '${_documentTypes[index]['type']}_captured.jpg';
        });
      }
    } catch (_) {
      // No camera (or it failed to open): choose a photo from the gallery.
      try {
        final XFile? image = await _picker.pickImage(
          source: ImageSource.gallery,
          maxWidth: 1600,
          maxHeight: 1600,
          imageQuality: 85,
        );
        if (image != null) {
          if (await _isTooLarge(image)) return;
          if (!mounted) return;
          setState(() {
            _uploadedDocPaths[index] = image.path;
            _uploadedDocNames[index] = image.name;
          });
        }
      } catch (_) {}
    }
  }

  static const String _stillLoadingMessage = 'The address list is still loading. Please wait a moment.';

  bool _validateStep(int step) {
    setState(() => _errorMessage = null);
    if (step == 3 && _catalogue == null) {
      // The address fields aren't on screen yet, so the form can't check them.
      setState(() => _errorMessage = _catalogueError ?? _stillLoadingMessage);
      return false;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return false;
    if (step == 3) {
      // The server still asks for a map pin. Catch a barangay the app has no
      // point for here, not after the documents have been uploaded.
      final unpinned = [_home, if (!_sameAsPersonalAddress) _business]
          .where((form) => form.barangay != null && form.pin == null)
          .map((form) => form.barangay!.name)
          .toList();
      if (unpinned.isNotEmpty) {
        setState(() => _errorMessage = 'The app has no map point for ${unpinned.join(' and ')} yet, '
            'so the server would reject this address. Please update the app.');
        return false;
      }
    }
    return true;
  }

  Future<void> _submitBuyerRegistration() async {
    if (!_validateStep(1) || !_validateStep(2) || !_validateStep(3)) return;

    // The server needs all four documents. Without this check the request
    // would fail only after uploading the ones that were taken.
    final missingDocs = [
      for (int i = 0; i < _documentTypes.length; i++)
        if (_uploadedDocPaths[i] == null) _documentTypes[i]['label']!,
    ];
    if (missingDocs.isNotEmpty) {
      setState(() => _errorMessage = 'Take a photo of: ${missingDocs.join(', ')}.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final cleanDigits = _phoneController.text.replaceAll(RegExp(r'\D'), '');
    String formattedPhone = _phoneController.text.trim();
    if (cleanDigits.startsWith('63') && cleanDigits.length == 12) {
      formattedPhone = '+$cleanDigits';
    } else if (cleanDigits.startsWith('9') && cleanDigits.length == 10) {
      formattedPhone = '+63$cleanDigits';
    } else if (cleanDigits.startsWith('09') && cleanDigits.length == 11) {
      formattedPhone = '+63${cleanDigits.substring(1)}';
    }

    final String firstName = _firstNameController.text.trim();
    final String middleName = _middleNameController.text.trim();
    final String lastName = _lastNameController.text.trim();
    final String fullName = middleName.isNotEmpty ? '$firstName $middleName $lastName' : '$firstName $lastName';

    // Exactly the fields the backend's address check reads. gps_coordinates
    // is a point inside the chosen barangay (see _AddressForm.pin), so the
    // backend's "Confirm pin" rule passes without a map.
    final Map<String, String>? personalAddressObj = _home.toPayload();
    final Map<String, String>? businessAddressObj =
        _sameAsPersonalAddress ? personalAddressObj : _business.toPayload();
    if (personalAddressObj == null || businessAddressObj == null) {
      setState(() {
        _isSubmitting = false;
        _errorMessage = 'Go back to step 3 and choose your province, city or municipality and barangay.';
      });
      return;
    }

    // Build document metadata maps separately from local file paths
    final List<Map<String, String>> documentMaps = List.generate(4, (index) {
      final docInfo = _documentTypes[index];
      final customName = _uploadedDocNames[index] ?? docInfo['defaultName']!;
      final customPath = _uploadedDocPaths[index];

      String docUrl = '${ApiConstants.baseUrl}/media/documents/doc_${index + 1}.jpg';
      if (customPath != null && (customPath.startsWith('http://') || customPath.startsWith('https://'))) {
        docUrl = customPath;
      }

      return {
        'type': docInfo['type']!,
        'name': customName,
        'url': docUrl,
      };
    });

    final List<String> cleanDocUrls = List.generate(4, (index) {
      return '${ApiConstants.baseUrl}/media/documents/doc_${index + 1}.jpg';
    });

    final Map<String, dynamic> payload = {
      'role': 'Bulk_Buyer',
      'user_type': 'business',
      'firstname': firstName,
      'lastname': lastName,
      'first_name': firstName,
      'middle_name': middleName,
      'last_name': lastName,
      'full_name': fullName,
      'name': fullName,
      'business_name': _businessNameController.text.trim(),
      'company_name': _businessNameController.text.trim(),
      'business_type': _businessType,
      'date_of_birth': _dobController.text.trim(),
      'username': _usernameController.text.trim(),
      'email': _emailController.text.trim(),
      'phone_number': formattedPhone,
      'phonenumber': formattedPhone,
      'mobile_number': formattedPhone,
      'password': _passwordController.text,
      'personal_address': personalAddressObj,
      'business_address': businessAddressObj,
      'street_address': personalAddressObj['street_address'],
      'postal_code': personalAddressObj['postal_code'],
      'province': personalAddressObj['province'],
      'municipality_city': personalAddressObj['municipality_city'],
      'barangay': personalAddressObj['barangay'],
      'country': 'Philippines',
      'documents': documentMaps,
      'document_paths': _uploadedDocPaths, // Separate actual local file path strings (XFile.path)
      // document_types[i] is the type of document_paths[i], so the upload
      // never depends on the order of the photo grid.
      'document_types': [for (final d in _documentTypes) d['type']!],
      'document_urls': cleanDocUrls,
    };

    // The payload holds the password and personal details, so it is never
    // printed here. RegistrationService logs a copy with the password
    // hidden, in debug builds only.
    debugPrint('--- [BULK BUYER REGISTRATION SUBMISSION] ---');

    final bool success = await RegistrationService.submitRegistration(
      role: 'Bulk_Buyer',
      data: payload,
    );

    if (mounted) {
      setState(() => _isSubmitting = false);
      void openVerification() {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => BuyerMailboxVerificationScreen(
              phoneNumber: formattedPhone,
              email: _emailController.text.trim(),
            ),
          ),
        );
      }

      if (success) {
        _registerMayHaveSucceeded = false;
        openVerification();
        return;
      }
      if (RegistrationService.lastRegisterTimedOut) _registerMayHaveSucceeded = true;
      final error = RegistrationService.lastError;
      if (_registerMayHaveSucceeded && RegistrationService.isUsernameTaken(error)) {
        // The earlier attempt timed out after it reached the server, and
        // now the username is taken: most likely by that same attempt.
        final goOn = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('You may already be registered'),
            content: const Text(
              'Your last attempt took too long, but the server probably saved it: this username is '
              'now taken. Continue to verification with this account, or go back and choose a '
              'different username if this is not yours.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Change username'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.white),
                child: const Text('Continue to verification'),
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
      setState(() {
        _errorMessage = error ?? 'Registration failed. Please check your information and try again.';
      });
    }
  }

  /// Set when a register request timed out after reaching the server, so a
  /// later "username already in use" can be recognised as our own account.
  bool _registerMayHaveSucceeded = false;

  /// Back on steps 2 to 4 shows the previous step (everything typed stays).
  /// Returns false on step 1, where Back leaves the registration.
  bool _goToPreviousStep() {
    if (_currentStep <= 1) return false;
    setState(() {
      _currentStep--;
      _errorMessage = null;
    });
    return true;
  }

  /// True once anything was typed, picked or photographed, so leaving asks first.
  bool _hasTypedSomething() =>
      _dobController.text != _defaultDob ||
      _businessType != _businessTypeOptions.first ||
      [
        _businessNameController,
        _firstNameController,
        _middleNameController,
        _lastNameController,
        _usernameController,
        _emailController,
        _phoneController,
        _passwordController,
        _confirmPasswordController,
        _home.street,
        _business.street,
      ].any((c) => c.text.trim().isNotEmpty) ||
      _home.province != null ||
      _business.province != null ||
      _uploadedDocPaths.any((path) => path != null);

  @override
  void dispose() {
    _businessNameController.dispose();
    _firstNameController.dispose();
    _middleNameController.dispose();
    _lastNameController.dispose();
    _dobController.dispose();
    _usernameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _countryController.dispose();
    _regionController.dispose();
    _home.dispose();
    _business.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // The app bar arrow, "Back to Previous Step" / "Cancel Registration" and
    // the Android back button all follow these rules: one step back at a
    // time, nothing while sending, and a question before leaving with
    // typed details.
    return SignUpBackGuard(
      busy: _isSubmitting,
      onBack: _goToPreviousStep,
      hasUnsavedInput: _hasTypedSomething,
      title: SignUpBackGuard.leaveSignUpTitle,
      message: SignUpBackGuard.leaveSignUpMessage,
      leaveLabel: 'Leave',
      color: primaryOrange,
      child: Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Colors.grey),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: _isSubmitting ? null : () => Navigator.maybePop(context),
        ),
        title: Text(
          'Step $_currentStep of 4 . Buyer Registration',
          style: const TextStyle(color: primaryOrange, fontSize: 14, fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton(
            // Step 4 is the document photos; the other steps are the form.
            onPressed: () => showHelpSheet(
              context,
              topic: _currentStep == 4 ? 'documents' : 'signup',
              forBuyer: true,
            ),
            child: const Text('Help', style: TextStyle(color: primaryOrange, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Step Progress Indicator Bar
              Row(
                children: List.generate(4, (index) {
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: index == 3 ? 0 : 4),
                      child: Divider(
                        color: index < _currentStep ? primaryOrange : const Color(0xFFE0E0E0),
                        thickness: 4,
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 24),

              if (_currentStep == 1) ...[
                const Text('Business & Personal Info', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text('Register your business to source directly from verified local produce farms.', style: TextStyle(fontSize: 14, color: Colors.grey)),
                const SizedBox(height: 24),
                _buildTextField(l10n.translate('business_name').toUpperCase(), _businessNameController, Icons.business_outlined, hint: 'e.g. Metro Fresh Wholesalers Inc.'),
                _buildDropdownField<String>(
                  'BUSINESS CATEGORY',
                  TextEditingController(text: _businessType),
                  Icons.category_outlined,
                  items: _businessTypeOptions,
                  itemLabel: (type) => type,
                  onChanged: (type) => setState(() => _businessType = type),
                ),
                _buildTextField(l10n.translate('first_name').toUpperCase(), _firstNameController, Icons.person_outline, hint: 'e.g. Maria'),
                _buildTextField(l10n.translate('middle_name').toUpperCase(), _middleNameController, Icons.person_outline, hint: 'e.g. Santos', isOptional: true),
                _buildTextField(l10n.translate('last_name').toUpperCase(), _lastNameController, Icons.person, hint: 'e.g. Dela Cruz'),
                _buildDateField('${l10n.translate('dob').toUpperCase()} (YYYY-MM-DD)',_dobController, Icons.cake_outlined, onTap: _selectDateOfBirth),
              ] else if (_currentStep == 2) ...[
                const Text('Account Credentials', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text('Set up your login details and contact info for order updates.', style: TextStyle(fontSize: 14, color: Colors.grey)),
                const SizedBox(height: 24),
                _buildTextField(l10n.translate('username_caps'), _usernameController, Icons.alternate_email, hint: 'e.g. metro_fresh_buyer'),
                _buildTextField(l10n.translate('email_address').toUpperCase(), _emailController, Icons.email_outlined, hint: 'e.g. procurement@metrofresh.ph', keyboardType: TextInputType.emailAddress),
                _buildTextField(l10n.translate('phone_caps'), _phoneController, Icons.phone_android_outlined, hint: '9XXXXXXXXX', keyboardType: TextInputType.phone, maxLength: 10),
                _buildTextField(
                  l10n.translate('password_caps'),
                  _passwordController,
                  Icons.lock_outline,
                  obscureText: _obscurePassword,
                  onChanged: (_) => setState(() {}),
                  suffixIcon: IconButton(
                    icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility, color: Colors.grey),
                    tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                    onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
                PasswordStrengthIndicator(
                  password: _passwordController.text,
                  email: _emailController.text,
                  name: '${_firstNameController.text} ${_lastNameController.text}',
                ),
                const SizedBox(height: 16),
                _buildTextField(
                  l10n.translate('re_enter_password_caps'),
                  _confirmPasswordController,
                  Icons.lock_reset,
                  obscureText: _obscureConfirmPassword,
                  suffixIcon: IconButton(
                    icon: Icon(_obscureConfirmPassword ? Icons.visibility_off : Icons.visibility, color: Colors.grey),
                    tooltip: _obscureConfirmPassword ? 'Show password' : 'Hide password',
                    onPressed: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
                  ),
                ),
              ] else if (_currentStep == 3) ...[
                const Text('Business Location', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text('Provide your registered business and delivery address.', style: TextStyle(fontSize: 14, color: Colors.grey)),
                const SizedBox(height: 24),
                _buildTextField(l10n.translate('region').toUpperCase(), _regionController, Icons.layers_outlined, readOnly: true),
                if (_catalogue == null)
                  _buildCatalogueStatus()
                else
                  ..._buildAddressFields(_home, l10n, labelPrefix: ''),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Checkbox(
                      value: _sameAsPersonalAddress,
                      activeColor: primaryOrange,
                      onChanged: (val) {
                        if (val != null) setState(() => _sameAsPersonalAddress = val);
                      },
                    ),
                    const Expanded(
                      child: Text('Business address is same as personal address', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.black87)),
                    ),
                  ],
                ),
                if (!_sameAsPersonalAddress && _catalogue != null) ...[
                  const SizedBox(height: 16),
                  const Text('SEPARATE BUSINESS ADDRESS', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: primaryOrange)),
                  const SizedBox(height: 12),
                  ..._buildAddressFields(_business, l10n, labelPrefix: 'BUSINESS '),
                ],
              ] else if (_currentStep == 4) ...[
                const Text('Upload Documents', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text('Capture or attach commercial buyer permits to verify your business account.', style: TextStyle(fontSize: 14, color: Colors.grey)),
                const SizedBox(height: 30),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 16,
                  childAspectRatio: 0.85,
                  children: List.generate(4, (index) {
                    final docInfo = _documentTypes[index];
                    final filePath = _uploadedDocPaths[index];
                    return _buildUploadBox(
                      docInfo['label']!,
                      filePath,
                      () => _pickDocumentImage(index),
                      'TAP TO CAPTURE',
                    );
                  }),
                ),
              ],

              const SizedBox(height: 24),

              if (_errorMessage != null && _errorMessage!.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 20),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: Colors.redAccent, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(fontSize: 12, color: Colors.red, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              ElevatedButton(
                onPressed: _isSubmitting
                    ? null
                    : () {
                        if (_currentStep < 4) {
                          if (_validateStep(_currentStep)) {
                            setState(() => _currentStep++);
                          }
                        } else {
                          _submitBuyerRegistration();
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryOrange,
                  minimumSize: const Size(double.infinity, 56),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _isSubmitting
                    ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : Text(
                        _currentStep < 4 ? 'Continue' : 'Register Business Account',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
              ),
              const SizedBox(height: 16),
              Center(
                child: TextButton(
                  onPressed: _isSubmitting ? null : () => Navigator.maybePop(context),
                  child: Text(_currentStep > 1 ? 'Back to Previous Step' : 'Cancel Registration', style: const TextStyle(color: Colors.grey)),
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildTextField(
    String label,
    TextEditingController controller,
    IconData icon, {
    String? hint,
    bool readOnly = false,
    bool obscureText = false,
    Widget? suffixIcon,
    TextInputType? keyboardType,
    ValueChanged<String>? onChanged,
    int? maxLength,
    bool isOptional = false,
  }) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black87)),
          const SizedBox(height: 8),
          TextFormField(
            controller: controller,
            readOnly: readOnly,
            obscureText: obscureText,
            keyboardType: keyboardType,
            onChanged: onChanged,
            maxLength: maxLength,
            decoration: InputDecoration(
              prefixIcon: Icon(icon, color: primaryOrange),
              suffixIcon: suffixIcon,
              hintText: hint,
              hintStyle: TextStyle(color: Colors.grey.shade400),
              filled: readOnly,
              fillColor: readOnly ? Colors.grey.shade100 : null,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
              counterText: "",
            ),
            validator: (value) {
              if (isOptional) return null;
              if (value == null || value.trim().isEmpty) return l10n.translate('required');
              
              if (controller == _emailController) {
                if (!value.contains('@')) return l10n.translate('invalid_email');
              }
              
              if (controller == _phoneController) {
                if (value.length < 10) return l10n.translate('invalid_phone');
              }

              if (controller == _passwordController) {
                final pwdError = PasswordValidator.validatePasswordString(
                  value,
                  email: _emailController.text,
                  name: '${_firstNameController.text} ${_lastNameController.text}',
                );
                return pwdError;
              }

              if (controller == _confirmPasswordController) {
                if (value != _passwordController.text) return l10n.translate('passwords_not_match');
              }

              if (controller == _home.postal || controller == _business.postal) {
                if (!RegExp(r'^\d{4}$').hasMatch(value.trim())) return 'Enter the 4-digit postal code.';
              }

              return null;
            },
          ),
        ],
      ),
    );
  }

  /// Province, city/municipality and barangay pickers plus street and postal
  /// code for one address. The pickers only offer the backend's Region III
  /// names, so the backend's check accepts them.
  List<Widget> _buildAddressFields(_AddressForm form, AppLocalizations l10n, {required String labelPrefix}) {
    final provinces = _catalogue?.provinces ?? const <Region3Province>[];
    final cities = form.province?.cities ?? const <Region3City>[];
    final barangays = form.city?.barangays ?? const <Region3Place>[];
    return [
      _buildDropdownField<Region3Province>(
        '$labelPrefix${l10n.translate('province').toUpperCase()}',
        form.provinceText,
        Icons.map_outlined,
        items: provinces,
        itemLabel: (p) => p.name,
        onChanged: (p) => setState(() => form.chooseProvince(p)),
        hint: l10n.translate('select_province_hint'),
      ),
      _buildDropdownField<Region3City>(
        '$labelPrefix${l10n.translate('municipality_city').toUpperCase()}',
        form.cityText,
        Icons.location_city_outlined,
        items: cities,
        itemLabel: (c) => c.name,
        onChanged: (c) => _chooseCity(form, c),
        hint: l10n.translate('select_municipality_hint'),
        enabled: cities.isNotEmpty,
      ),
      _buildDropdownField<Region3Place>(
        '$labelPrefix${l10n.translate('barangay').toUpperCase()}',
        form.barangayText,
        Icons.location_on_outlined,
        items: barangays,
        itemLabel: (b) => b.name,
        onChanged: (b) => setState(() => form.chooseBarangay(b, _catalogue?.pinFor(b))),
        hint: l10n.translate('select_barangay_hint'),
        enabled: barangays.isNotEmpty,
      ),
      _buildTextField(
        '$labelPrefix${l10n.translate('street_address').toUpperCase()}',
        form.street,
        Icons.add_road_outlined,
        hint: 'e.g. Suite 401 Commercial Hub',
      ),
      _buildTextField(
        '$labelPrefix${l10n.translate('postal_code').toUpperCase()}',
        form.postal,
        Icons.markunread_mailbox_outlined,
        // A known code is filled in and locked: the backend rejects any other.
        hint: form.city == null ? 'Filled in after you pick a city' : 'Enter the 4-digit postal code',
        readOnly: form.city == null || form.postalLocked,
        keyboardType: TextInputType.number,
        maxLength: 4,
      ),
    ];
  }

  /// Shown on step 3 while the address list loads, or if it failed to.
  Widget _buildCatalogueStatus() {
    if (_loadingCatalogue) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Row(
          children: [
            SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: primaryOrange)),
            SizedBox(width: 12),
            Expanded(child: Text('Loading Region III addresses...', style: TextStyle(color: Colors.grey))),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _catalogueError ?? 'Could not load the address list.',
            style: const TextStyle(fontSize: 13, color: Colors.redAccent, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _retryCatalogue,
            icon: const Icon(Icons.refresh, color: primaryOrange),
            label: const Text('Try again', style: TextStyle(color: primaryOrange)),
          ),
        ],
      ),
    );
  }

  Widget _buildDateField(String label, TextEditingController controller, IconData icon, {required VoidCallback onTap}) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black87)),
          const SizedBox(height: 8),
          TextFormField(
            controller: controller,
            readOnly: true,
            onTap: onTap,
            decoration: InputDecoration(
              prefixIcon: Icon(icon, color: primaryOrange),
              suffixIcon: const Icon(Icons.calendar_month_outlined, color: primaryOrange),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
            ),
            validator: (value) => value == null || value.trim().isEmpty ? l10n.translate('required') : null,
          ),
        ],
      ),
    );
  }

  Widget _buildDropdownField<T>(
    String label,
    TextEditingController controller,
    IconData icon, {
    required List<T> items,
    required String Function(T) itemLabel,
    required void Function(T) onChanged,
    String? hint,
    bool enabled = true,
  }) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black87)),
          const SizedBox(height: 8),
          TextFormField(
            controller: controller,
            readOnly: true,
            enabled: enabled,
            onTap: enabled
                ? () {
                    showModalBottomSheet(
                      context: context,
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                      ),
                      builder: (context) {
                        return Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Text(label, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                            ),
                            const Divider(),
                            Expanded(
                              child: ListView.builder(
                                itemCount: items.length,
                                itemBuilder: (context, index) {
                                  final item = items[index];
                                  return ListTile(
                                    title: Text(itemLabel(item)),
                                    onTap: () {
                                      onChanged(item);
                                      Navigator.pop(context);
                                    },
                                  );
                                },
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  }
                : null,
            decoration: InputDecoration(
              prefixIcon: Icon(icon, color: enabled ? primaryOrange : Colors.grey),
              suffixIcon: const Icon(Icons.keyboard_arrow_down, color: Colors.grey),
              hintText: hint,
              hintStyle: TextStyle(color: Colors.grey.shade400),
              filled: !enabled,
              fillColor: enabled ? null : Colors.grey.shade100,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
            ),
            validator: (value) => value == null || value.trim().isEmpty ? l10n.translate('required') : null,
          ),
        ],
      ),
    );
  }

  Widget _buildUploadBox(String label, String? filePath, VoidCallback onPick, String hint) {
    bool isUploaded = filePath != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.black87), maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 8),
        Expanded(
          child: GestureDetector(
            onTap: onPick,
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: isUploaded ? primaryOrange : Colors.grey.shade300, width: isUploaded ? 2 : 1),
              ),
              child: Center(
                child: isUploaded
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: kIsWeb
                            ? Image.network(filePath, fit: BoxFit.cover, width: double.infinity, height: double.infinity)
                            : Image.file(File(filePath), fit: BoxFit.cover, width: double.infinity, height: double.infinity),
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.camera_alt, color: Colors.grey.shade400, size: 30),
                          const SizedBox(height: 8),
                          Text(
                            hint,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 9, color: primaryOrange, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// One address on step 3: the chosen Region III names plus street and ZIP.
class _AddressForm {
  Region3Province? province;
  Region3City? city;
  Region3Place? barangay;

  /// A point inside the chosen barangay, sent as gps_coordinates. It comes
  /// from assets/data/region3_pins.json, where every point was checked
  /// against the backend's own boundaries. It's the barangay, not the house.
  String? pin;

  /// True when the backend knows the city's postal code. It is filled in and
  /// can't be edited then, since the backend would reject any other code.
  bool postalLocked = false;

  final provinceText = TextEditingController();
  final cityText = TextEditingController();
  final barangayText = TextEditingController();
  final street = TextEditingController();
  final postal = TextEditingController();

  void chooseProvince(Region3Province value) {
    if (identical(value, province)) return;
    province = value;
    provinceText.text = value.name;
    city = null;
    cityText.clear();
    barangay = null;
    barangayText.clear();
    pin = null;
    postal.clear();
    postalLocked = false;
  }

  void chooseCity(Region3City value, String? knownPostalCode) {
    if (identical(value, city)) return;
    city = value;
    cityText.text = value.name;
    barangay = null;
    barangayText.clear();
    pin = null;
    postalLocked = knownPostalCode != null;
    postal.text = knownPostalCode ?? '';
  }

  void chooseBarangay(Region3Place value, String? pinInside) {
    barangay = value;
    barangayText.text = value.name;
    pin = pinInside;
  }

  /// The backend's address fields, or null until all three names are picked.
  Map<String, String>? toPayload() {
    final p = province, c = city, b = barangay;
    if (p == null || c == null || b == null) return null;
    return {
      'street_address': street.text.trim(),
      'barangay': b.name,
      'municipality_city': c.name,
      'province': p.name,
      'postal_code': postal.text.trim(),
      'country': 'Philippines',
      'gps_coordinates': ?pin,
    };
  }

  void dispose() {
    provinceText.dispose();
    cityText.dispose();
    barangayText.dispose();
    street.dispose();
    postal.dispose();
  }
}
