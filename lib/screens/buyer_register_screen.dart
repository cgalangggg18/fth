import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../localization/app_localizations.dart';
import '../models/address/philippine_address_models.dart';
import '../services/address_service.dart';
import '../services/api_constants.dart';
import '../services/registration_service.dart';
import '../utils/password_validator.dart';
import '../widgets/password_strength_indicator.dart';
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
  final _dobController = TextEditingController(text: '1998-05-24');
  String _businessType = 'Wholesaler';

  // --- STEP 2: CREDENTIALS CONTROLLERS ---
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  // --- STEP 3: LOCATION (PSGC) CONTROLLERS ---
  final _countryController = TextEditingController(text: 'Philippines');
  final _regionController = TextEditingController();
  final _provinceController = TextEditingController();
  final _municipalityController = TextEditingController();
  final _barangayController = TextEditingController();
  final _streetController = TextEditingController();
  final _postalCodeController = TextEditingController();

  // Business Address Controllers (if separate)
  bool _sameAsPersonalAddress = true;
  final _bizProvinceController = TextEditingController();
  final _bizCityController = TextEditingController();
  final _bizBarangayController = TextEditingController();
  final _bizStreetController = TextEditingController();
  final _bizPostalCodeController = TextEditingController();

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

  // PSGC Address Services
  final AddressService _addressService = AddressService();
  List<Region> _regions = [];
  List<Province> _provinces = [];
  List<Municipality> _municipalities = [];
  List<Barangay> _barangays = [];

  List<Municipality> _bizMunicipalities = [];
  List<Barangay> _bizBarangays = [];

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
    _loadRegions();
  }

  Future<void> _loadRegions() async {
    try {
      final regions = await _addressService.getRegions();
      if (mounted) {
        setState(() {
          _regions = regions;
        });
        if (regions.isNotEmpty) {
          _onRegionChanged(regions.first);
        }
      }
    } catch (_) {}
  }

  Future<void> _onRegionChanged(Region region) async {
    setState(() {
      _regionController.text = region.name;
      _provinceController.clear();
      _municipalityController.clear();
      _barangayController.clear();
      _postalCodeController.clear();
      _provinces = [];
      _municipalities = [];
      _barangays = [];
    });
    try {
      final provinces = await _addressService.getProvinces(region.code);
      if (mounted) {
        setState(() {
          _provinces = provinces;
        });
        if (provinces.isNotEmpty) {
          _onProvinceChanged(provinces.first, isBusiness: false);
          _onProvinceChanged(provinces.first, isBusiness: true);
        }
      }
    } catch (_) {}
  }

  Future<void> _onProvinceChanged(Province province, {bool isBusiness = false}) async {
    if (isBusiness) {
      setState(() {
        _bizProvinceController.text = province.name;
        _bizCityController.clear();
        _bizBarangayController.clear();
        _bizPostalCodeController.clear();
        _bizMunicipalities = [];
        _bizBarangays = [];
      });
      final fetched = await _addressService.getMunicipalities(province.code);
      if (mounted) setState(() => _bizMunicipalities = fetched);
    } else {
      setState(() {
        _provinceController.text = province.name;
        _municipalityController.clear();
        _barangayController.clear();
        _postalCodeController.clear();
        _municipalities = [];
        _barangays = [];
      });
      try {
        final municipalities = await _addressService.getMunicipalities(province.code);
        if (mounted) {
          setState(() {
            _municipalities = municipalities;
          });
          if (municipalities.isNotEmpty) {
            _onMunicipalityChanged(municipalities.first, isBusiness: false);
          }
        }
      } catch (_) {}
    }
  }

  Future<void> _onMunicipalityChanged(Municipality municipality, {bool isBusiness = false}) async {
    final autoPostal = _addressService.getPostalCode(municipality.name);
    if (isBusiness) {
      setState(() {
        _bizCityController.text = municipality.name;
        _bizBarangayController.clear();
        if (autoPostal.isNotEmpty) _bizPostalCodeController.text = autoPostal;
        _bizBarangays = [];
      });
      final fetched = await _addressService.getBarangays(municipality.code);
      if (mounted) setState(() => _bizBarangays = fetched);
    } else {
      setState(() {
        _municipalityController.text = municipality.name;
        _barangayController.clear();
        _postalCodeController.text = autoPostal;
        _barangays = [];
      });
      try {
        final barangays = await _addressService.getBarangays(municipality.code);
        if (mounted) {
          setState(() {
            _barangays = barangays;
          });
        }
      } catch (_) {}
    }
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

  Future<void> _pickDocumentImage(int index) async {
    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );
      if (image != null) {
        final fileLength = await image.length();
        if (fileLength > 10 * 1024 * 1024) {
          setState(() => _errorMessage = 'File size exceeds maximum allowed size of 10 MB.');
          return;
        }

        setState(() {
          _uploadedDocPaths[index] = image.path;
          _uploadedDocNames[index] = image.name.isNotEmpty ? image.name : '${_documentTypes[index]['type']}_captured.jpg';
        });
      }
    } catch (_) {
      try {
        final XFile? image = await _picker.pickImage(
          source: ImageSource.gallery,
          imageQuality: 85,
        );
        if (image != null) {
          setState(() {
            _uploadedDocPaths[index] = image.path;
            _uploadedDocNames[index] = image.name;
          });
        }
      } catch (_) {}
    }
  }

  bool _validateStep(int step) {
    setState(() => _errorMessage = null);
    return _formKey.currentState?.validate() ?? false;
  }

  Future<void> _submitBuyerRegistration() async {
    if (!_validateStep(1) || !_validateStep(2) || !_validateStep(3)) return;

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

    final Map<String, dynamic> personalAddressObj = {
      'region': _regionController.text.trim().isNotEmpty ? _regionController.text.trim() : 'Central Luzon',
      'province': _provinceController.text.trim().isNotEmpty ? _provinceController.text.trim() : 'Pampanga',
      'municipality': _municipalityController.text.trim().isNotEmpty ? _municipalityController.text.trim() : 'Apalit',
      'city': _municipalityController.text.trim().isNotEmpty ? _municipalityController.text.trim() : 'Apalit',
      'municipality_city': _municipalityController.text.trim().isNotEmpty ? _municipalityController.text.trim() : 'Apalit',
      'barangay': _barangayController.text.trim().isNotEmpty ? _barangayController.text.trim() : 'Balucuc',
      'baranggay': _barangayController.text.trim().isNotEmpty ? _barangayController.text.trim() : 'Balucuc',
      'house_number': _streetController.text.trim().isNotEmpty ? _streetController.text.trim() : '123 Main St',
      'street': _streetController.text.trim().isNotEmpty ? _streetController.text.trim() : 'Main St',
      'street_address': _streetController.text.trim().isNotEmpty ? _streetController.text.trim() : '123 Main St',
      'postal_code': _postalCodeController.text.trim().isNotEmpty ? _postalCodeController.text.trim() : '2016',
      'country': 'Philippines',
    };

    final Map<String, dynamic> businessAddressObj = _sameAsPersonalAddress
        ? Map<String, dynamic>.from(personalAddressObj)
        : {
            'region': _regionController.text.trim().isNotEmpty ? _regionController.text.trim() : 'Central Luzon',
            'province': _bizProvinceController.text.trim().isNotEmpty ? _bizProvinceController.text.trim() : _provinceController.text.trim(),
            'municipality': _bizCityController.text.trim().isNotEmpty ? _bizCityController.text.trim() : _municipalityController.text.trim(),
            'city': _bizCityController.text.trim().isNotEmpty ? _bizCityController.text.trim() : _municipalityController.text.trim(),
            'municipality_city': _bizCityController.text.trim().isNotEmpty ? _bizCityController.text.trim() : _municipalityController.text.trim(),
            'barangay': _bizBarangayController.text.trim().isNotEmpty ? _bizBarangayController.text.trim() : _barangayController.text.trim(),
            'baranggay': _bizBarangayController.text.trim().isNotEmpty ? _bizBarangayController.text.trim() : _barangayController.text.trim(),
            'house_number': _bizStreetController.text.trim().isNotEmpty ? _bizStreetController.text.trim() : _streetController.text.trim(),
            'street': _bizStreetController.text.trim().isNotEmpty ? _bizStreetController.text.trim() : _streetController.text.trim(),
            'street_address': _bizStreetController.text.trim().isNotEmpty ? _bizStreetController.text.trim() : _streetController.text.trim(),
            'postal_code': _bizPostalCodeController.text.trim().isNotEmpty ? _bizPostalCodeController.text.trim() : _postalCodeController.text.trim(),
            'country': 'Philippines',
          };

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
      'document_urls': cleanDocUrls,
    };

    debugPrint('--- [BULK BUYER REGISTRATION SUBMISSION] ---');
    debugPrint('Payload: ${jsonEncode(payload)}');

    final bool success = await RegistrationService.submitRegistration(
      role: 'Bulk_Buyer',
      data: payload,
    );

    if (mounted) {
      setState(() => _isSubmitting = false);
      if (success) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => BuyerMailboxVerificationScreen(
              phoneNumber: formattedPhone,
              email: _emailController.text.trim(),
            ),
          ),
        );
      } else {
        setState(() {
          _errorMessage = RegistrationService.lastError ?? 'Registration failed. Please check your information and try again.';
        });
      }
    }
  }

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
    _provinceController.dispose();
    _municipalityController.dispose();
    _barangayController.dispose();
    _streetController.dispose();
    _postalCodeController.dispose();
    _bizProvinceController.dispose();
    _bizCityController.dispose();
    _bizBarangayController.dispose();
    _bizStreetController.dispose();
    _bizPostalCodeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Colors.grey),
          onPressed: () {
            if (_currentStep > 1) {
              setState(() => _currentStep--);
            } else {
              Navigator.pop(context);
            }
          },
        ),
        title: Text(
          'Step $_currentStep of 4 . Buyer Registration',
          style: const TextStyle(color: primaryOrange, fontSize: 14, fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton(
            onPressed: () {},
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
                _buildDateField(l10n.translate('dob').toUpperCase() + ' (YYYY-MM-DD)', _dobController, Icons.cake_outlined, onTap: _selectDateOfBirth),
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
                    onPressed: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
                  ),
                ),
              ] else if (_currentStep == 3) ...[
                const Text('Business Location', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text('Provide your registered business and delivery address.', style: TextStyle(fontSize: 14, color: Colors.grey)),
                const SizedBox(height: 24),
                _buildDropdownField<Region>(
                  l10n.translate('region').toUpperCase(),
                  _regionController,
                  Icons.layers_outlined,
                  items: _regions,
                  itemLabel: (r) => r.name,
                  onChanged: _onRegionChanged,
                  hint: l10n.translate('select_region_hint'),
                ),
                _buildDropdownField<Province>(
                  l10n.translate('province').toUpperCase(),
                  _provinceController,
                  Icons.map_outlined,
                  items: _provinces,
                  itemLabel: (p) => p.name,
                  onChanged: (p) => _onProvinceChanged(p, isBusiness: false),
                  hint: l10n.translate('select_province_hint'),
                  enabled: _provinces.isNotEmpty,
                ),
                _buildDropdownField<Municipality>(
                  l10n.translate('municipality_city').toUpperCase(),
                  _municipalityController,
                  Icons.location_city_outlined,
                  items: _municipalities,
                  itemLabel: (m) => m.name,
                  onChanged: (m) => _onMunicipalityChanged(m, isBusiness: false),
                  hint: l10n.translate('select_municipality_hint'),
                  enabled: _municipalities.isNotEmpty,
                ),
                _buildDropdownField<Barangay>(
                  l10n.translate('barangay').toUpperCase(),
                  _barangayController,
                  Icons.location_on_outlined,
                  items: _barangays,
                  itemLabel: (b) => b.name,
                  onChanged: (b) => setState(() => _barangayController.text = b.name),
                  hint: l10n.translate('select_barangay_hint'),
                  enabled: _barangays.isNotEmpty,
                ),
                _buildTextField(l10n.translate('street_address').toUpperCase(), _streetController, Icons.add_road_outlined, hint: 'e.g. Suite 401 Commercial Hub'),
                _buildTextField(l10n.translate('postal_code').toUpperCase(), _postalCodeController, Icons.markunread_mailbox_outlined, hint: 'e.g. 2000', readOnly: true),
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
                if (!_sameAsPersonalAddress) ...[
                  const SizedBox(height: 16),
                  const Text('SEPARATE BUSINESS ADDRESS', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: primaryOrange)),
                  const SizedBox(height: 12),
                  _buildDropdownField<Province>(
                    'BUSINESS PROVINCE',
                    _bizProvinceController,
                    Icons.map_outlined,
                    items: _provinces,
                    itemLabel: (p) => p.name,
                    onChanged: (p) => _onProvinceChanged(p, isBusiness: true),
                    enabled: _provinces.isNotEmpty,
                  ),
                  _buildDropdownField<Municipality>(
                    'BUSINESS CITY / MUNICIPALITY',
                    _bizCityController,
                    Icons.location_city_outlined,
                    items: _bizMunicipalities,
                    itemLabel: (m) => m.name,
                    onChanged: (m) => _onMunicipalityChanged(m, isBusiness: true),
                    enabled: _bizMunicipalities.isNotEmpty,
                  ),
                  _buildDropdownField<Barangay>(
                    'BUSINESS BARANGAY',
                    _bizBarangayController,
                    Icons.location_on_outlined,
                    items: _bizBarangays,
                    itemLabel: (b) => b.name,
                    onChanged: (b) => setState(() => _bizBarangayController.text = b.name),
                    enabled: _bizBarangays.isNotEmpty,
                  ),
                  _buildTextField('BUSINESS STREET ADDRESS', _bizStreetController, Icons.add_road_outlined, hint: 'e.g. Building A Lot 3'),
                  _buildTextField('BUSINESS POSTAL CODE', _bizPostalCodeController, Icons.markunread_mailbox_outlined, hint: 'e.g. 2000'),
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
                  onPressed: () {
                    if (_currentStep > 1) {
                      setState(() => _currentStep--);
                    } else {
                      Navigator.pop(context);
                    }
                  },
                  child: Text(_currentStep > 1 ? 'Back to Previous Step' : 'Cancel Registration', style: const TextStyle(color: Colors.grey)),
                ),
              ),
            ],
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

              return null;
            },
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
