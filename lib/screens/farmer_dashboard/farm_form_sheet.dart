import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/farm_service.dart';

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

  const primaryGreen = Color(0xFF4CAF50);
  const darkGreen = Color(0xFF2E7D32);

  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (innerContext, setModalState) {
          OutlineInputBorder inputBorder({Color color = const Color(0xFFD0D7DE)}) =>
              OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: color),
              );

          return Padding(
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
                      Text(
                        isEditing ? 'Edit Farm (#${existingFarm.id})' : 'Add Another Farm',
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(sheetContext, false),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: 'Farm Label / Name (Optional)',
                      hintText: 'e.g. Calulut Main Lot',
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
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                          ],
                          decoration: InputDecoration(
                            labelText: 'Farm Size (Hectares)',
                            hintText: 'e.g. 12.30',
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
                          decoration: InputDecoration(
                            labelText: 'Status',
                            border: inputBorder(),
                            focusedBorder: inputBorder(color: darkGreen),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'Active', child: Text('Active')),
                            DropdownMenuItem(value: 'Inactive', child: Text('Inactive')),
                          ],
                          onChanged: (val) {
                            if (val != null) setModalState(() => status = val);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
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
                    controller: streetCtrl,
                    decoration: InputDecoration(
                      labelText: 'Street Address / Lot',
                      hintText: 'e.g. Blk 70 Lot 7 Purok 4',
                      border: inputBorder(),
                      focusedBorder: inputBorder(color: darkGreen),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: barangayCtrl,
                          decoration: InputDecoration(
                            labelText: 'Barangay',
                            hintText: 'e.g. Calulut',
                            border: inputBorder(),
                            focusedBorder: inputBorder(color: darkGreen),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: cityCtrl,
                          decoration: InputDecoration(
                            labelText: 'City / Municipality',
                            hintText: 'e.g. San Fernando',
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
                          controller: provinceCtrl,
                          decoration: InputDecoration(
                            labelText: 'Province',
                            hintText: 'e.g. Pampanga',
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
                            labelText: 'Postal Code',
                            hintText: 'e.g. 2000',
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
                          controller: countryCtrl,
                          decoration: InputDecoration(
                            labelText: 'Country',
                            hintText: 'Philippines',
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
                            labelText: 'GPS / Region Note',
                            hintText: 'e.g. Central Luzon',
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
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.red.shade200),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline, color: Colors.redAccent, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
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
                              final parsedSize = double.tryParse(sizeCtrl.text.trim());
                              if (parsedSize == null || parsedSize <= 0) {
                                setModalState(() {
                                  errorMessage = 'Farm size must be greater than 0 ha (e.g. 12.30 ha).';
                                });
                                return;
                              }

                              setModalState(() {
                                isSaving = true;
                                errorMessage = null;
                              });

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
                                    content: Text(opResult.message),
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
                          : Text(
                              isEditing ? 'Save Farm Changes' : 'Create Farm',
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );

  return result ?? false;
}
