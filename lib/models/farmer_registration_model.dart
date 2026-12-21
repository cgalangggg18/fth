import '../services/api_constants.dart';

class FarmerRegistrationModel {
  String phoneNumber = '';
  String email = '';
  String username = '';
  String password = '';

  String firstName = '';
  String middleName = '';
  String lastName = '';
  String dateOfBirth = ''; // YYYY-MM-DD, must be 18+
  String userCountry = '';
  String userRegion = '';
  String userRegionCode = '';
  String userProvince = '';
  String userProvinceCode = '';
  String userMunicipality = '';
  String userMunicipalityCode = '';
  String userBarangay = '';
  String userBarangayCode = '';
  String userStreetAddress = '';
  String userHouseNumber = '';
  String userPostalCode = '';

  String farmSize = '';
  String farmCountry = '';
  String farmRegion = '';
  String farmRegionCode = '';
  String farmProvince = '';
  String farmProvinceCode = '';
  String farmMunicipality = '';
  String farmMunicipalityCode = '';
  String farmBarangay = '';
  String farmBarangayCode = '';
  String farmStreetAddress = '';
  String farmHouseNumber = '';
  String farmPostalCode = '';

  // Local file paths captured from camera
  String? utilityBillPath;
  String? validIDPath;
  String? ownersAddressDocPath;
  String? ownershipDocsPath;
  String? profilePhotoPath;

  bool isVerified = false; // Added to track verification status

  bool get utilityBillUploaded => utilityBillPath != null;
  bool get validIDUploaded => validIDPath != null;
  bool get ownersAddressDocUploaded => ownersAddressDocPath != null;
  bool get ownershipDocsUploaded => ownershipDocsPath != null;
  bool get profilePhotoUploaded => profilePhotoPath != null;

  /// The five doc_type values /api/farmers/v2/register/ requires, one upload
  /// each (backend: farmers/registration_v2.py DOCUMENT_TYPES).
  static const List<String> requiredDocumentTypes = [
    'Utility Bills',
    'Valid_ID',
    'Owner_Address',
    'Farm_Ownership',
    'Profile_Photo',
  ];

  /// Local file path captured for each required doc_type (null = missing).
  Map<String, String?> get documentPathsByType => {
        'Utility Bills': utilityBillPath,
        'Valid_ID': validIDPath,
        'Owner_Address': ownersAddressDocPath,
        'Farm_Ownership': ownershipDocsPath,
        'Profile_Photo': profilePhotoPath,
      };

  /// Required doc_types that have no captured file yet.
  List<String> get missingDocumentTypes => requiredDocumentTypes
      .where((type) => (documentPathsByType[type] ?? '').isEmpty)
      .toList();

  bool get allDocumentsUploaded => missingDocumentTypes.isEmpty;

  bool get isComplete {
    return phoneNumber.isNotEmpty &&
        email.isNotEmpty &&
        username.isNotEmpty &&
        password.isNotEmpty &&
        firstName.isNotEmpty &&
        lastName.isNotEmpty &&
        dateOfBirth.isNotEmpty &&
        userBarangay.isNotEmpty &&
        userMunicipality.isNotEmpty &&
        farmSize.isNotEmpty &&
        farmBarangay.isNotEmpty &&
        farmMunicipality.isNotEmpty &&
        allDocumentsUploaded;
  }

  String get fullName => '$firstName $middleName $lastName'.trim().replaceAll('  ', ' ');

  Map<String, dynamic> toJson() {
    final List<String> localDocPaths = [];
    final List<String> httpDocUrls = [];
    final List<String> docTypes = [];

    // One entry per required doc_type, in the same order, so
    // document_paths[i] is always the file for document_types[i].
    final paths = documentPathsByType;
    for (final type in requiredDocumentTypes) {
      final path = paths[type];
      if (path == null || path.isEmpty) continue;
      localDocPaths.add(path);
      httpDocUrls.add(path.startsWith('http') ? path : '${ApiConstants.baseUrl}/media/documents/doc_${localDocPaths.length}.jpg');
      docTypes.add(type);
    }

    // Guarantee at least 4 valid http/https URLs in documents array
    while (httpDocUrls.length < 4) {
      int next = httpDocUrls.length + 1;
      httpDocUrls.add('${ApiConstants.baseUrl}/media/documents/doc_$next.jpg');
    }

    String formattedPhone = phoneNumber.trim();
    String digits = formattedPhone.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('0')) digits = '63${digits.substring(1)}';
    if (digits.length == 10 && !digits.startsWith('63')) digits = '63$digits';
    if (digits.isNotEmpty) formattedPhone = '+$digits';

    return {
      'phonenumber': formattedPhone,
      'phone_number': formattedPhone,
      'mobile_number': formattedPhone,
      if (email.isNotEmpty) 'email': email,
      'username': username,
      'password': password,
      'firstname': firstName,
      'first_name': firstName,
      if (middleName.isNotEmpty) 'middlename': middleName,
      if (middleName.isNotEmpty) 'middle_name': middleName,
      'lastname': lastName,
      'last_name': lastName,
      if (dateOfBirth.isNotEmpty) 'date_of_birth': dateOfBirth,
      'role': 'Farmer',
      // Flattened Address fields
      'region': userRegion,
      'province': userProvince,
      'city': userMunicipality,
      'municipality': userMunicipality,
      'baranggay': userBarangay,
      'barangay': userBarangay,
      'house_number': userHouseNumber,
      'street': userStreetAddress,
      'postal_code': userPostalCode,
      'country': 'Philippines',
      // Flattened Farm fields
      'farm_size': farmSize,
      'farm_region': farmRegion,
      'farm_province': farmProvince,
      'farm_city': farmMunicipality,
      'farm_municipality': farmMunicipality,
      'farm_baranggay': farmBarangay,
      'farm_barangay': farmBarangay,
      'farm_house_number': farmHouseNumber,
      'farm_street': farmStreetAddress,
      'farm_postal_code': farmPostalCode,
      // For the map pins only (taken out before sending).
      if (userBarangayCode.isNotEmpty) 'app_barangay_code': userBarangayCode,
      if (farmBarangayCode.isNotEmpty) 'app_farm_barangay_code': farmBarangayCode,
      // Guarantee valid http/https URLs in documents array and separate local file paths
      'documents': httpDocUrls,
      'document_paths': localDocPaths,
      'document_urls': httpDocUrls,
      'document_types': docTypes,
    };
  }
}
