import 'dart:math';
import 'package:flutter/material.dart';
import '../../services/auth_service.dart';
import '../../services/crop_service.dart';
import '../../services/farm_service.dart';
import '../../widgets/notification_bell_button.dart';
import '../settings_screen.dart';
import 'farm_form_sheet.dart';

class FarmerProfileTab extends StatefulWidget {
  final Map<String, dynamic>? initialUser;
  final VoidCallback onLogout;
  final VoidCallback? onFarmsChanged;

  const FarmerProfileTab({
    super.key,
    this.initialUser,
    required this.onLogout,
    this.onFarmsChanged,
  });

  @override
  State<FarmerProfileTab> createState() => _FarmerProfileTabState();
}

class _FarmerProfileTabState extends State<FarmerProfileTab> {
  static const Color _primaryGreen = Color(0xFF4CAF50);
  static const Color _darkGreen = Color(0xFF2E7D32);
  static const Color _lightGreenBg = Color(0xFFE8F5E9);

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

  int _getCngFarmActiveCropsCount(int farmId, int fallbackCount, int totalFarms) {
    final savedCrops = CropService.savedCrops;
    final matchingCrops = savedCrops.where((c) => c.farmId == farmId).length;
    if (matchingCrops > 0) return matchingCrops;
    
    // Fallback: if only 1 farm exists or farmId is null/unlinked, assign saved crops
    if (totalFarms == 1 && savedCrops.isNotEmpty) {
      return savedCrops.length;
    }
    return max(fallbackCount, matchingCrops);
  }

  int _getCngTotalActiveCrops(List<FarmModel> farms) {
    final savedCrops = CropService.savedCrops;
    if (savedCrops.isNotEmpty) {
      return savedCrops.length;
    }
    return farms.fold(0, (sum, f) => sum + f.activeCropsCount);
  }

  void _showEditCngProfileSheet(BuildContext context, Map<String, dynamic> user) {
    final nameCtrl = TextEditingController(
      text: (user['full_name'] ?? user['name'] ?? user['username'] ?? '').toString().trim(),
    );
    final usernameCtrl = TextEditingController(
      text: (user['username'] ?? '').toString().trim(),
    );

    String rawPhone = (user['phone_number'] ?? user['phone'] ?? '').toString().trim();
    String cleanDigits = rawPhone.replaceAll(RegExp(r'\D'), '');
    if (cleanDigits.startsWith('63') && cleanDigits.length == 12) {
      cleanDigits = cleanDigits.substring(2);
    } else if (cleanDigits.startsWith('09') && cleanDigits.length == 11) {
      cleanDigits = cleanDigits.substring(1);
    }
    final phoneCtrl = TextEditingController(text: cleanDigits);

    bool isSavingCng = false;
    String? cngError;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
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

            return Padding(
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
                        const Text(
                          'Edit Farmer Profile',
                          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(sheetCtx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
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
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: 'Mobile Number (+63)',
                        hintText: '9XXXXXXXXX',
                        prefixText: '+63 ',
                        prefixStyle: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black87),
                        prefixIcon: const Icon(Icons.phone_android, color: _primaryGreen),
                        border: inputBorder(),
                        focusedBorder: inputBorder(color: _darkGreen),
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (cngError != null && cngError!.isNotEmpty) ...[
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
                      height: 50,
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

                                final result = await AuthService().updateCngFarmerProfile(
                                  fullName: nameVal,
                                  username: usernameCtrl.text.trim(),
                                  phoneNumber: phoneCtrl.text.trim(),
                                );

                                if (!sheetCtx.mounted) return;

                                if (result.success) {
                                  setModalState(() => isSavingCng = false);
                                  setState(() {
                                    _userData = result.updatedUser ?? AuthService.currentUserData;
                                  });
                                  widget.onFarmsChanged?.call();
                                  Navigator.pop(sheetCtx);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('✅ Farmer profile updated successfully!'),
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
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: isSavingCng
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : const Text(
                                'Save Profile Changes',
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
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
  }

  @override
  Widget build(BuildContext context) {
    final rawUser = _userData ?? widget.initialUser ?? AuthService.currentUserData ?? {};
    final Map<String, dynamic> user = rawUser['user'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(rawUser['user'] as Map)
        : rawUser;

    final fullName = (user['full_name'] ?? user['name'] ?? user['username'] ?? 'Farmer')
        .toString()
        .trim();
    final username = (user['username'] ?? '').toString().trim();
    final email = (user['email'] ?? '').toString().trim();
    final phone = (user['phone_number'] ?? user['phone'] ?? '').toString().trim();
    final initials = _getCngInitials(fullName);

    return AnimatedBuilder(
      animation: FarmService.instance,
      builder: (context, _) {
        final farmService = FarmService.instance;
        final farms = farmService.farms;

        double totalArea = 0.0;
        for (final f in farms) {
          totalArea += f.size;
        }

        final totalActiveCrops = _getCngTotalActiveCrops(farms);

        return RefreshIndicator(
          color: _darkGreen,
          onRefresh: () async {
            await Future.wait([
              farmService.fetchFarms(),
              CropService.loadCrops(),
              _refreshProfile(),
            ]);
            widget.onFarmsChanged?.call();
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            children: [
              // --- 1. REDESIGNED CLICKABLE PROFILE HEADER CARD WITH EDIT PENCIL & CHEVRON ---
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                elevation: 0,
                child: InkWell(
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
                          children: [
                            Stack(
                              children: [
                                CircleAvatar(
                                  radius: 30,
                                  backgroundColor: _lightGreenBg,
                                  child: Text(
                                    initials,
                                    style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                      color: _darkGreen,
                                    ),
                                  ),
                                ),
                                Positioned(
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(
                                      color: _primaryGreen,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.edit,
                                      color: Colors.white,
                                      size: 11,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          fullName,
                                          style: const TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.black87,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: _lightGreenBg,
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: const Text(
                                          'Verified',
                                          style: TextStyle(
                                            color: _darkGreen,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                      const NotificationBellButton(),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  if (email.isNotEmpty)
                                    Text(
                                      email,
                                      style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    )
                                  else if (username.isNotEmpty)
                                    Text(
                                      '@$username',
                                      style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                                    ),
                                  if (phone.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      _formatCngPhone(phone),
                                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right,
                              color: _darkGreen,
                              size: 22,
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        // --- 3-COLUMN SUMMARY STRIP ---
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _buildCngSummaryCol('FARMS', '${farms.length}', Icons.landscape_outlined, _primaryGreen),
                            Container(height: 28, width: 1, color: Colors.grey.shade200),
                            _buildCngSummaryCol('TOTAL AREA', '${totalArea.toStringAsFixed(2)} ha', Icons.square_foot, Colors.blue.shade700),
                            Container(height: 28, width: 1, color: Colors.grey.shade200),
                            _buildCngSummaryCol('ACTIVE CROPS', '$totalActiveCrops', Icons.eco_outlined, Colors.orange.shade800),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Text(
                        'My Farms',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: _lightGreenBg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${farms.length}',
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
                    onPressed: () async {
                      final added = await showFarmFormSheet(context: context);
                      if (added && context.mounted) {
                        widget.onFarmsChanged?.call();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('New farm added to your account.'),
                            backgroundColor: _darkGreen,
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add Farm'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _primaryGreen,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              if (farmService.isLoading && farms.isEmpty)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(color: _primaryGreen),
                  ),
                )
              else if (farms.isEmpty)
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: const Text(
                    'No farms registered yet. Tap "Add Farm" to add your first farm.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey),
                  ),
                )
              else
                ...farms.map((farm) {
                  final isSelected = farmService.selectedFarmId == farm.id;
                  final isActiveStatus = farm.status.toLowerCase() == 'active';
                  final dynamicCropCount = _getCngFarmActiveCropsCount(
                    farm.id,
                    farm.activeCropsCount,
                    farms.length,
                  );

                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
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
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Text(
                                    farm.name.isNotEmpty ? farm.name : 'Farm #${farm.id}',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'ID #${farm.id}',
                                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: isActiveStatus ? _lightGreenBg : Colors.orange.shade50,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                farm.status,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: isActiveStatus ? _darkGreen : Colors.orange.shade800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.location_on_outlined, size: 17, color: _darkGreen),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                farm.address.formattedAddress,
                                style: TextStyle(fontSize: 13, color: Colors.grey.shade800),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(Icons.square_foot, size: 16, color: Colors.grey.shade700),
                            const SizedBox(width: 6),
                            Text(
                              'Size: ${farm.formattedSize}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(width: 16),
                            Icon(Icons.eco_outlined, size: 16, color: Colors.grey.shade700),
                            const SizedBox(width: 4),
                            Text(
                              '$dynamicCropCount active crop(s)',
                              style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                            ),
                          ],
                        ),
                        const Divider(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (!isSelected)
                              TextButton.icon(
                                onPressed: () {
                                  farmService.selectFarm(farm);
                                  widget.onFarmsChanged?.call();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Active farm switched to ${farm.name} (#${farm.id}).'),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.check_circle_outline, size: 18, color: _darkGreen),
                                label: const Text('Use on Dashboard', style: TextStyle(color: _darkGreen)),
                              )
                            else
                              Container(
                                margin: const EdgeInsets.only(right: 8),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: _primaryGreen,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.check_circle, color: Colors.white, size: 14),
                                    SizedBox(width: 4),
                                    Text(
                                      'Selected on Dashboard',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            OutlinedButton.icon(
                              onPressed: () async {
                                final updated = await showFarmFormSheet(
                                  context: context,
                                  existingFarm: farm,
                                );
                                if (updated && context.mounted) {
                                  widget.onFarmsChanged?.call();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Farm details updated.'),
                                      backgroundColor: _darkGreen,
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text('Edit'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
              const SizedBox(height: 12),
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _lightGreenBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.accessibility_new, color: _darkGreen, size: 20),
                  ),
                  title: const Text(
                    'Settings & Accessibility',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Font size (Small, Medium, Large) & display preferences',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const SettingsScreen()),
                    );
                  },
                ),
              ),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: widget.onLogout,
                  icon: const Icon(Icons.logout, color: Colors.red),
                  label: const Text(
                    'Log Out',
                    style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: Colors.red.shade200),
                    backgroundColor: Colors.red.shade50.withValues(alpha: 0.4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCngSummaryCol(String label, String value, IconData icon, Color color) {
    return Column(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(height: 2),
        Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color)),
        Text(label, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.grey)),
      ],
    );
  }
}
