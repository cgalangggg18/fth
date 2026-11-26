import 'package:flutter/material.dart';
import '../../services/auth_service.dart';
import '../../services/farm_service.dart';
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

  String _formatPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('63') && digits.length == 12) {
      return '+63 ${digits.substring(2, 5)} ${digits.substring(5, 8)} ${digits.substring(8)}';
    }
    return raw.isEmpty ? 'Not provided' : raw;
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

    return AnimatedBuilder(
      animation: FarmService.instance,
      builder: (context, _) {
        final farmService = FarmService.instance;
        final farms = farmService.farms;

        return RefreshIndicator(
          color: _darkGreen,
          onRefresh: () async {
            await Future.wait([
              farmService.fetchFarms(),
              _refreshProfile(),
            ]);
            widget.onFarmsChanged?.call();
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: _lightGreenBg,
                      child: const Icon(Icons.person, color: _darkGreen, size: 30),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            fullName,
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                          if (email.isNotEmpty)
                            Text(
                              email,
                              style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                            )
                          else if (username.isNotEmpty)
                            Text(
                              '@$username',
                              style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                            ),
                          if (phone.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              _formatPhone(phone),
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: _lightGreenBg,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        'Verified',
                        style: TextStyle(
                          color: _darkGreen,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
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

                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSelected ? _primaryGreen : Colors.grey.shade200,
                        width: isSelected ? 1.8 : 1,
                      ),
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
                              '${farm.activeCropsCount} active crop(s)',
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
                              const Padding(
                                padding: EdgeInsets.only(right: 12),
                                child: Text(
                                  'Selected on Dashboard',
                                  style: TextStyle(
                                    color: _darkGreen,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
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
              const SizedBox(height: 16),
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
}