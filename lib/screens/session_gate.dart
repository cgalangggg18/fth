import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/farmer_registration_provider.dart';
import '../providers/user_provider.dart';
import '../services/auth_service.dart';
import 'buyer_dashboard/buyer_dashboard_screen.dart';
import 'farmer_dashboard/farmer_dashboard_screen.dart';
import 'logistics_dashboard/logistics_dashboard_screen.dart';
import 'language_selection_screen.dart';
import '../widgets/startup_loading.dart';

/// First screen of the app. If a login was saved on this device (see
/// [AuthService.restoreSession]) it opens that role's dashboard directly, so
/// closing the app or browser tab does not log the user out. Otherwise it
/// shows the usual language → role → login flow.
class SessionGate extends StatefulWidget {
  const SessionGate({super.key});

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> {
  late final Future<bool?> _restore = _restoreBehindSplash();

  /// Restores the saved login while the startup animation plays. The splash
  /// stays at least [_minimumSplash], so the logo animation can finish
  /// instead of flashing past when there is nothing to restore.
  static const Duration _minimumSplash = Duration(milliseconds: 1400);

  static Future<bool?> _restoreBehindSplash() async {
    final (restored, _) = await (AuthService.restoreSession(), Future<void>.delayed(_minimumSplash)).wait;
    return restored;
  }

  /// Same profile hand-off the login screen does after a fresh login.
  void _fillFarmerProvider() {
    final uData = AuthService.currentUserData;
    if (uData == null) return;
    final farmerProvider = Provider.of<FarmerRegistrationProvider>(context, listen: false);
    farmerProvider.updateAccountDetails(
      username: uData['username']?.toString(),
      email: uData['email']?.toString(),
      phoneNumber: uData['phone_number']?.toString() ?? uData['phonenumber']?.toString(),
    );
    farmerProvider.updateUserDetails(
      firstName: uData['first_name']?.toString() ?? uData['firstname']?.toString(),
      lastName: uData['last_name']?.toString() ?? uData['lastname']?.toString(),
      barangay: uData['baranggay']?.toString() ?? uData['barangay']?.toString(),
      municipality: uData['municipality']?.toString(),
      province: uData['province']?.toString(),
    );
    if (uData['farm_size'] != null) {
      farmerProvider.updateFarmDetails(farmSize: uData['farm_size'].toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool?>(
      future: _restore,
      // The splash fades into the first real screen.
      builder: (context, snapshot) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        child: KeyedSubtree(
          key: ValueKey(snapshot.connectionState == ConnectionState.done),
          child: _screenFor(context, snapshot),
        ),
      ),
    );
  }

  Widget _screenFor(BuildContext context, AsyncSnapshot<bool?> snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const StartupLoading();
        }
        final isBusiness = snapshot.data;
        if (isBusiness == null) return const LanguageSelectionScreen();

        if (AuthService.isLogisticsSession) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            final users = Provider.of<UserProvider>(context, listen: false);
            if (users.selectedRole != UserRole.logistics) users.setRole(UserRole.logistics);
          });
          return const LogisticsDashboardScreen();
        }

        final role = isBusiness ? UserRole.bulkBuyer : UserRole.farmer;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final users = Provider.of<UserProvider>(context, listen: false);
          if (users.selectedRole != role) users.setRole(role);
          if (!isBusiness) _fillFarmerProvider();
        });
        return isBusiness ? const BuyerDashboardScreen() : const FarmerDashboardScreen();
  }
}
