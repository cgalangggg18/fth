import 'package:flutter/material.dart';
import '../localization/app_phrases.dart';
import '../services/region3_address_service.dart';
import 'signup_style.dart';
import '../utils/capitalize_input.dart';

/// One address picked from the backend's Region III list: the province,
/// city and barangay names, street and ZIP, and a map pin inside the
/// barangay. Used by the Bulk Buyer and Logistics sign-ups.
class Region3AddressForm {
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

  /// [knownPostalCode] is the city's one ZIP (filled in and locked);
  /// [suggestedPostalCode] the main ZIP of a city with several (filled in,
  /// still editable).
  void chooseCity(Region3City value, String? knownPostalCode, {String? suggestedPostalCode}) {
    if (identical(value, city)) return;
    city = value;
    cityText.text = value.name;
    barangay = null;
    barangayText.clear();
    pin = null;
    postalLocked = knownPostalCode != null;
    postal.text = knownPostalCode ?? suggestedPostalCode ?? '';
  }

  /// [suggestedPostalCode]: a barangay with its own ZIP in a city with
  /// several (Balibago, Angeles: 2024). Never replaces a locked code.
  void chooseBarangay(Region3Place value, String? pinInside, {String? suggestedPostalCode}) {
    barangay = value;
    barangayText.text = value.name;
    pin = pinInside;
    if (!postalLocked && suggestedPostalCode != null) postal.text = suggestedPostalCode;
  }

  /// The backend's address fields, or null until all three names are picked.
  /// The address for registration. Without a pin from the Region III list
  /// it says `no_pin: true` (capstone ticket 48): the account is created and
  /// the pin is added later with "Add map pin".
  Map<String, Object>? toPayload() {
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
      if (pin == null) 'no_pin': true,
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


/// Province, city/municipality and barangay pickers (from [catalogue]),
/// street and postal code for one [Region3AddressForm]. Calls [onChanged]
/// after every pick so the screen rebuilds. Used by the Logistics sign-up.
class Region3AddressFields extends StatelessWidget {
  final Region3AddressForm form;
  final Region3Catalogue catalogue;
  final Color accent;
  final VoidCallback onChanged;

  const Region3AddressFields({
    super.key,
    required this.form,
    required this.catalogue,
    required this.accent,
    required this.onChanged,
  });

  Future<void> _pick<T>(
    BuildContext context, {
    required String title,
    required List<T> items,
    required String Function(T) label,
    required void Function(T) choose,
  }) async {
    final picked = await showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheet) => SizedBox(
        height: MediaQuery.of(sheet).size.height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TrText(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: items.length,
                itemBuilder: (_, i) => ListTile(
                  title: Text(label(items[i])),
                  onTap: () => Navigator.pop(sheet, items[i]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    choose(picked);
    onChanged();
  }

  /// The box (its label goes above it, [SignUpLabeled]); [icon] is not shown.
  InputDecoration _decoration(BuildContext context, String label, IconData icon, {bool enabled = true, String? hint}) =>
      SignUpStyle.decoration(accent: accent, hint: context.tr(hint ?? 'Choose'), enabled: enabled);

  Widget _picker(
    BuildContext context, {
    required String label,
    required TextEditingController controller,
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return SignUpLabeled(
      label: label,
      child: TextFormField(
        controller: controller,
        readOnly: true,
        enabled: enabled,
        onTap: enabled ? onTap : null,
        decoration: _decoration(context, label, icon, enabled: enabled).copyWith(
          suffixIcon: const Icon(Icons.keyboard_arrow_down),
        ),
        validator: (v) => v == null || v.trim().isEmpty ? context.tr('Required') : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cities = form.province?.cities ?? const <Region3City>[];
    final barangays = form.city?.barangays ?? const <Region3Place>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _picker(
          context,
          label: 'Province',
          controller: form.provinceText,
          icon: Icons.map_outlined,
          enabled: true,
          onTap: () => _pick<Region3Province>(
            context,
            title: 'Province',
            items: catalogue.provinces,
            label: (p) => p.name,
            choose: form.chooseProvince,
          ),
        ),
        _picker(
          context,
          label: 'City / municipality',
          controller: form.cityText,
          icon: Icons.location_city_outlined,
          enabled: cities.isNotEmpty,
          onTap: () => _pick<Region3City>(
            context,
            title: 'City / municipality',
            items: cities,
            label: (c) => c.name,
            choose: (c) => form.chooseCity(c, catalogue.postalCodeFor(c), suggestedPostalCode: catalogue.suggestedPostalCodeFor(c)),
          ),
        ),
        _picker(
          context,
          label: 'Barangay',
          controller: form.barangayText,
          icon: Icons.location_on_outlined,
          enabled: barangays.isNotEmpty,
          onTap: () => _pick<Region3Place>(
            context,
            title: 'Barangay',
            items: barangays,
            label: (b) => b.name,
            choose: (b) => form.chooseBarangay(
              b,
              catalogue.pinFor(b),
              suggestedPostalCode: form.city == null ? null : catalogue.suggestedPostalCodeFor(form.city!, barangay: b),
            ),
          ),
        ),
        SignUpLabeled(
          label: 'House number and street',
          child: TextFormField(
            inputFormatters: [CapitalizeInput.words],
            controller: form.street,
            textCapitalization: TextCapitalization.words,
            decoration: _decoration(context, 'House number and street', Icons.add_road_outlined, hint: 'e.g. 12 Rizal St.'),
            validator: (v) => v == null || v.trim().isEmpty ? context.tr('Required') : null,
          ),
        ),
        SignUpLabeled(
          label: 'Postal code',
          child: TextFormField(
            controller: form.postal,
            readOnly: form.city == null || form.postalLocked,
            keyboardType: TextInputType.number,
            maxLength: 4,
            decoration: _decoration(
              context,
              'Postal code',
              Icons.markunread_mailbox_outlined,
              enabled: !(form.city == null || form.postalLocked),
              hint: form.city == null ? 'Filled in after you pick a city' : 'Enter the 4-digit postal code',
            ).copyWith(counterText: ''),
            validator: (v) => RegExp(r'^\d{4}$').hasMatch((v ?? '').trim()) ? null : context.tr('Enter the 4-digit postal code'),
          ),
        ),
      ],
    );
  }
}
