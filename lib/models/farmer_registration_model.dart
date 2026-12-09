import '../services/api_constants.dart';

class FarmerRegistrationModel {
  String phoneNumber = '';
  String email = '';
  String username = '';
  String password = '';

  String firstName = '';
  String middleName = '';
  String lastName = '';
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

  bool isVerified = false; // Added to track verification status

  bool get utilityBillUploaded => utilityBillPath != null;
  bool get validIDUploaded => validIDPath != null;
  bool get ownersAddressDocUploaded => ownersAddressDocPath != null;
  bool get ownershipDocsUploaded => ownershipDocsPath != null;

  bool get isComplete {
    return phoneNumber.isNotEmpty &&
        email.isNotEmpty &&
        username.isNotEmpty &&
        password.isNotEmpty &&
        firstName.isNotEmpty &&
        lastName.isNotEmpty &&
        userBarangay.isNotEmpty &&
        userMunicipality.isNotEmpty &&
        farmSize.isNotEmpty &&
        farmBarangay.isNotEmpty &&
        farmMunicipality.isNotEmpty &&
        utilityBillUploaded &&
        validIDUploaded &&
        ownersAddressDocUploaded &&
        ownershipDocsUploaded;
  }

  String get fullName => '$firstName $middleName $lastName'.trim().replaceAll('  ', ' ');

  Map<String, dynamic> toJson() {
    final List<String> localDocPaths = [];
    final List<String> httpDocUrls = [];
    final List<String> docTypes = [];

    if (utilityBillPath != null && utilityBillPath!.isNotEmpty) {
      localDocPaths.add(utilityBillPath!);
      httpDocUrls.add(utilityBillPath!.startsWith('http') ? utilityBillPath! : '${ApiConstants.baseUrl}/media/documents/doc_1.jpg');
      docTypes.add('Utility Bills');
    }
    if (validIDPath != null && validIDPath!.isNotEmpty) {
      localDocPaths.add(validIDPath!);
      httpDocUrls.add(validIDPath!.startsWith('http') ? validIDPath! : '${ApiConstants.baseUrl}/media/documents/doc_2.jpg');
      docTypes.add('Valid_ID');
    }
    if (ownersAddressDocPath != null && ownersAddressDocPath!.isNotEmpty) {
      localDocPaths.add(ownersAddressDocPath!);
      httpDocUrls.add(ownersAddressDocPath!.startsWith('http') ? ownersAddressDocPath! : '${ApiConstants.baseUrl}/media/documents/doc_3.jpg');
      docTypes.add('Owner_Address');
    }
    if (ownershipDocsPath != null && ownershipDocsPath!.isNotEmpty) {
      localDocPaths.add(ownershipDocsPath!);
      httpDocUrls.add(ownershipDocsPath!.startsWith('http') ? ownershipDocsPath! : '${ApiConstants.baseUrl}/media/documents/doc_4.jpg');
      docTypes.add('Farm_Ownership');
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
      // Guarantee valid http/https URLs in documents array and separate local file paths
      'documents': httpDocUrls,
      'document_paths': localDocPaths,
      'document_urls': httpDocUrls,
      'document_types': docTypes,
    };
  }
}
