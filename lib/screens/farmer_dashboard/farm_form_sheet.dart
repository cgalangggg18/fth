import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../services/farm_service.dart';
import '../../utils/number_input.dart';
import 'form_back_guard.dart';
import '../../localization/app_phrases.dart';
import '../../services/region3_address_service.dart';
import '../../utils/capitalize_input.dart';

Future<bool> showFarmFormSheet({
  required BuildContext context,
  FarmModel? existingFarm,
}) async {
  final isEditing = existingFarm != null;
  final addr = existingFarm?.address ?? const FarmAddress();

  final nameCtrl = TextEditingController(text: existingFarm?.name ?? '');
  final sizeCtrl = TextEditingController(
    text: existingFarm != null && existingFarm.size > 0
        ? existingFarm.size.toStringAsFixed(2)
        : '',
  );
  final streetCtrl = TextEditingController(text: addr.streetAddress);
  final barangayCtrl = TextEditingController(text: addr.barangay);
  final cityCtrl = TextEditingController(text: addr.municipalityCity);
  final provinceCtrl = TextEditingController(
    text: addr.province.isNotEmpty ? addr.province : 'Pampanga',
  );
  final postalCtrl = TextEditingController(text: addr.postalCode);
  final countryCtrl = TextEditingController(
    text: addr.country.isNotEmpty ? addr.country : 'Philippines',
  );
  final gpsCtrl = TextEditingController(text: addr.gpsCoordinates);

  String status = (existingFarm?.status.toLowerCase() == 'inactive') ? 'Inactive' : 'Active';
  bool isSaving = false;
  String? errorMessage;

  // What the form started with, to tell whether Back would lose anything.
  final initialStatus = status;
  final fields = [nameCtrl, sizeCtrl, streetCtrl, barangayCtrl, cityCtrl, provinceCtrl, postalCtrl, countryCtrl, gpsCtrl];
  final initialTexts = [for (final c in fields) c.text];
  bool hasChanges() {
    if (status != initialStatus) return true;
    for (var i = 0; i < fields.length; i++) {
      if (fields[i].text.trim() != initialTexts[i].trim()) return true;
    }
    return false;
  }

  const primaryGreen = Color(0xFF4CAF50);
  const darkGreen = Color(0xFF2E7D32);

  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    // Back, X or a tap outside closes it (asking first about unsaved input).
    enableDrag: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      final content = StatefulBuilder(
        builder: (innerContext, setModalState) {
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
              bottom: MediaQuery.of(innerContext).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: TrText(
                          isEditing ? 'Edit Farm (#{id})' : 'Add Another Farm',
                          values: {'id': existingFarm?.id},
                          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: sheetContext.tr('Close'),
                        // Same as Back: waits while saving, asks about unsaved input.
                        onPressed: () => Navigator.maybePop(sheetContext),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    inputFormatters: [CapitalizeInput.words],
                    controller: nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: sheetContext.tr('Farm Label / Name (Optional)'),
                      hintText: sheetContext.tr('e.g. Calulut Main Lot'),
                      prefixIcon: const Icon(Icons.agriculture, color: primaryGreen),
                      border: inputBorder(),
                      focusedBorder: inputBorder(color: darkGreen),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: sizeCtrl,
                          // Numbers only, at most one dot and 2 decimals.
                          keyboardType: DecimalInput.keyboard,
                          inputFormatters: [FarmSizeInput.formatter],
                          decoration: InputDecoration(
                            labelText: sheetContext.tr('Farm Size (Hectares)'),
                            hintText: sheetContext.tr('e.g. 12.30'),
                            prefixIcon: const Icon(Icons.square_foot, color: primaryGreen),
                            border: inputBorder(),
                            focusedBorder: inputBorder(color: darkGreen),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          initialValue: status,
                          // Large text shortens the choice instead of overflowing.
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: sheetContext.tr('Status'),
                            border: inputBorder(),
                            focusedBorder: inputBorder(color: darkGreen),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'Active',
                              child: TrText('Active', maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                            DropdownMenuItem(
                              value: 'Inactive',
                              child: TrText('Inactive', maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                          ],
                          onChanged: (val) {
                            if (val != null) setModalState(() => status = val);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const TrText(
                    'FARM ADDRESS',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.7,
                      color: darkGreen,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    inputFormatters: [CapitalizeInput.words],
                    textCapitalization: TextCapitalization.words,
                    controller: streetCtrl,
                    decoration: InputDecoration(
                      labelText: sheetContext.tr('Street Address / Landmark'),
                      hintText: sheetContext.tr('e.g. Blk 70 Lot 7 Purok 4, near Barangay Hall'),
                      border: inputBorder(),
                      focusedBorder: inputBorder(color: darkGreen),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: barangayCtrl, textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            labelText: sheetContext.tr('Barangay'),
                            hintText: sheetContext.tr('e.g. Calulut'),
                            border: inputBorder(),
                            focusedBorder: inputBorder(color: darkGreen),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: cityCtrl, textCapitalization: TextCapitalization.words, inputFormatters: [CapitalizeInput.words],
                          decoration: InputDecoration(
                            labelText: sheetContext.tr('City / Municipality'),
                            hintText: sheetContext.tr('e.g. San Fernando'),
                            border: inputBorder(),
                            focusedBorder: inputBorder(color: darkGreen),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: provinceCtrl, textCapitalization: TextCapitalization.words, inputFormatters: [CapitalizeInput.words],
                          decoration: InputDecoration(
                            labelText: sheetContext.tr('Province'),
                            hintText: sheetContext.tr('e.g. Pampanga'),
                            border: inputBorder(),
                            focusedBorder: inputBorder(color: darkGreen),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: postalCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: sheetContext.tr('Postal Code'),
                            hintText: sheetContext.tr('e.g. 2000'),
                            border: inputBorder(),
                            focusedBorder: inputBorder(color: darkGreen),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: countryCtrl, textCapitalization: TextCapitalization.words, inputFormatters: [CapitalizeInput.words],
                          decoration: InputDecoration(
                            labelText: sheetContext.tr('Country'),
                            hintText: sheetContext.tr('Philippines'),
                            border: inputBorder(),
                            focusedBorder: inputBorder(color: darkGreen),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: gpsCtrl,
                          decoration: InputDecoration(
                            labelText: sheetContext.tr('Map pin'),
                            hintText: sheetContext.tr('Filled in from the barangay'),
                            border: inputBorder(),
                            focusedBorder: inputBorder(color: darkGreen),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (errorMessage != null && errorMessage!.isNotEmpty) ...[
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
                              errorMessage!,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.red,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: isSaving
                          ? null
                          : () async {
                              // Same farm size rule as sign-up: 0.1 to 1000 hectares.
                              final sizeError = FarmSizeInput.check(sizeCtrl.text);
                              if (sizeError != null) {
                                setModalState(() => errorMessage = sizeError);
                                return;
                              }
                              final parsedSize = DecimalInput.parse(sizeCtrl.text)!;

                              setModalState(() {
                                isSaving = true;
                                errorMessage = null;
                              });

                              // Delivery fees are worked out from the farm's
                              // map pin, so every saved farm gets one: the
                              // barangay's own pin (the same list as sign-up).
                              if (!looksLikeMapPin(gpsCtrl.text)) {
                                String? pin;
                                var listLoaded = true;
                                try {
                                  final catalogue = await Region3AddressService.load();
                                  pin = catalogue.pinForNames(
                                    province: provinceCtrl.text,
                                    city: cityCtrl.text,
                                    barangay: barangayCtrl.text,
                                  );
                                } catch (_) {
                                  listLoaded = false;
                                }
                                if (!sheetContext.mounted) return;
                                if (pin != null) {
                                  gpsCtrl.text = pin;
                                } else if (listLoaded) {
                                  setModalState(() {
                                    isSaving = false;
                                    errorMessage = sheetContext.trf(
                                      'Barangay "{barangay}" wasn\'t found in {city}, {province}. Check the spelling of the barangay, '
                                      'town and province, so the farm gets a map pin and deliveries can be priced.',
                                      {
                                        'barangay': barangayCtrl.text.trim(),
                                        'city': cityCtrl.text.trim(),
                                        'province': provinceCtrl.text.trim(),
                                      },
                                    );
                                  });
                                  return;
                                }
                                // The list couldn't load (no connection): save
                                // anyway; the pin is added on the next save.
                              }

                              // The server's own spelling of the place ("Pag-asa",
                              // not "pag asa"), which its address checks need.
                              try {
                                final official = (await Region3AddressService.load()).officialNames(
                                  province: provinceCtrl.text,
                                  city: cityCtrl.text,
                                  barangay: barangayCtrl.text,
                                );
                                if (!sheetContext.mounted) return;
                                if (official != null) {
                                  provinceCtrl.text = official.province;
                                  cityCtrl.text = official.city;
                                  barangayCtrl.text = official.barangay;
                                }
                              } catch (_) {
                                // No connection to the list: keep what was typed.
                              }
                              if (!sheetContext.mounted) return;

                              final newAddress = FarmAddress(
                                streetAddress: streetCtrl.text.trim(),
                                barangay: barangayCtrl.text.trim(),
                                municipalityCity: cityCtrl.text.trim(),
                                province: provinceCtrl.text.trim(),
                                postalCode: postalCtrl.text.trim(),
                                country: countryCtrl.text.trim().isEmpty
                                    ? 'Philippines'
                                    : countryCtrl.text.trim(),
                                gpsCoordinates: gpsCtrl.text.trim(),
                              );

                              final opResult = isEditing
                                  ? await FarmService.instance.updateFarm(
                                      farmId: existingFarm.id,
                                      farmName: nameCtrl.text.trim(),
                                      size: parsedSize,
                                      address: newAddress,
                                      status: status,
                                    )
                                  : await FarmService.instance.createFarm(
                                      farmName: nameCtrl.text.trim(),
                                      size: parsedSize,
                                      address: newAddress,
                                      status: status,
                                    );

                              if (!sheetContext.mounted) return;

                              if (opResult.success) {
                                setModalState(() => isSaving = false);
                                Navigator.pop(sheetContext, true);
                              } else {
                                setModalState(() {
                                  isSaving = false;
                                  errorMessage = opResult.message;
                                });
                                ScaffoldMessenger.of(sheetContext).showSnackBar(
                                  SnackBar(
                                    content: TrText(opResult.message),
                                    backgroundColor: Colors.red.shade700,
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryGreen,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: isSaving
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : TrText(
                              isEditing ? 'Save Farm Changes' : 'Create Farm',
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          );
          return FormBackGuard(isSheet: true, saving: isSaving, hasChanges: hasChanges, child: form);
        },
      );

      return _DisposeWhenClosed(controllers: fields, child: content);
    },
  );

  return result ?? false;
}

/// Frees the form's text controllers once the sheet has left the screen.
/// (Disposing them right after `showModalBottomSheet` returns would be too
/// early: the fields are still visible while the sheet slides away.)
class _DisposeWhenClosed extends StatefulWidget {
  final List<TextEditingController> controllers;
  final Widget child;

  const _DisposeWhenClosed({required this.controllers, required this.child});

  @override
  State<_DisposeWhenClosed> createState() => _DisposeWhenClosedState();
}

class _DisposeWhenClosedState extends State<_DisposeWhenClosed> {
  @override
  void dispose() {
    for (final controller in widget.controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
