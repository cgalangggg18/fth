import 'package:flutter/foundation.dart';

import '../models/address/philippine_address_models.dart';
import 'region3_address_service.dart';

/// Farmer sign-up's address lists: the backend's own Region III list, the
/// same one buyer and logistics sign-up use. The server only accepts these
/// exact names. It is downloaded once, then kept until the app closes.
///
/// Every method throws when the list can't be downloaded, so the screens
/// show "Try again".
class AddressService {
  final Future<Region3Catalogue> Function() _load;

  AddressService({Future<Region3Catalogue> Function()? load}) : _load = load ?? Region3AddressService.load;

  /// FTH serves Region III (Central Luzon) only, and the server refuses
  /// other addresses, so sign-up offers just this region.
  Future<List<Region>> getCentralLuzon() async {
    await _load();
    return [Region(code: '0300000000', name: 'Central Luzon', regionName: 'Region III')];
  }

  Future<List<Province>> getProvinces(String regionCode) async => [
        for (final p in (await _load()).provinces) Province(code: p.code, name: p.name, regionCode: regionCode),
      ];

  Future<List<Municipality>> getMunicipalities(String provinceCode) async => [
        for (final p in (await _load()).provinces)
          if (p.code == provinceCode)
            for (final c in p.cities) Municipality(code: c.code, name: c.name, provinceCode: p.code),
      ];

  Future<List<Barangay>> getBarangays(String municipalityCode) async => [
        for (final p in (await _load()).provinces)
          for (final c in p.cities)
            if (c.code == municipalityCode)
              for (final b in c.barangays) Barangay(code: b.code, name: b.name, municipalityCode: c.code),
      ];

  /// The postal code of [municipalityName] from the backend's list (with the
  /// codes it leaves out, see [region3PostalCodesMissing]), so it is the
  /// code the server checks. `locked` is true when the city has one code; a
  /// city with several, or one not found, stays editable.
  Future<({String code, bool locked})> lookupPostalCode(String municipalityName, {String province = ''}) async {
    try {
      final found = (await _load()).postalCodeForNames(city: municipalityName, province: province);
      if (found != null) return found;
    } catch (e) {
      debugPrint('Region III postal codes not loaded: ${e.runtimeType}');
    }
    return (code: '', locked: false);
  }
}
