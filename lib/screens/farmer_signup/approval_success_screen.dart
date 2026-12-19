import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:provider/provider.dart';
import '../../localization/app_localizations.dart';
import '../../providers/user_provider.dart';
import '../authentication_screen.dart';

class ApprovalSuccessScreen extends StatelessWidget {
  final bool isPendingReview;
  final String? statusMessage;

  const ApprovalSuccessScreen({
    super.key,
    this.isPendingReview = true,
    this.statusMessage,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final userProvider = Provider.of<UserProvider>(context);

    // Determine the role name for the greeting
    String roleName = "User";
    if (userProvider.selectedRole == UserRole.farmer) {
      roleName = l10n?.translate('farmer') ?? 'Farmer';
    } else if (userProvider.selectedRole == UserRole.logistics) {
      roleName = l10n?.translate('logistics') ?? 'Logistics';
    } else if (userProvider.selectedRole == UserRole.bulkBuyer) {
      roleName = l10n?.translate('bulk_buyer') ?? 'Bulk Buyer';
    }

    final isFarmer = userProvider.selectedRole == UserRole.farmer;
    final isBulkBuyer = userProvider.selectedRole == UserRole.bulkBuyer;

    final Color primaryColor = isFarmer
        ? const Color(0xFF4CAF50)
        : (isBulkBuyer ? const Color(0xFFF57C00) : const Color(0xFF03A9F4));

    final Color secondaryColor = isFarmer
        ? const Color(0xFFE8F5E9)
        : (isBulkBuyer ? const Color(0xFFFFF3E0) : const Color(0xFFE1F5FE));

    // Sign-up is finished: Back does the same as "Proceed to Log In"
    // instead of going into the finished sign-up or out of the app.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) AuthenticationScreen.backToLogin(context);
      },
      child: Scaffold(
        backgroundColor: AppColors.surface,
        body: SafeArea(
          // Fills the screen, and scrolls only when large text makes it taller.
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 20),
                      Text(
                        l10n?.translate('complete_welcome') ?? 'Registration Submitted',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey),
                      ),
                      Text(
                        isPendingReview ? 'Pending Admin Review' : (l10n?.translate('welcome_title') ?? 'Welcome!'),
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: AppColors.text),
                      ),
                      const Spacer(),
                      Center(
                        child: Column(
                          children: [
                            Container(
                              width: 160,
                              height: 160,
                              decoration: BoxDecoration(
                                color: secondaryColor,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                isPendingReview ? Icons.hourglass_top_rounded : Icons.check_circle_rounded,
                                color: primaryColor,
                                size: 90,
                              ),
                            ),
                            const SizedBox(height: 36),
                            Text(
                              isPendingReview ? 'Application Pending Review' : (l10n?.translate('account_approved') ?? 'Account Approved!'),
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: AppColors.text),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              statusMessage ??
                                  (isPendingReview
                                      ? 'Your application and verification details for $roleName have been received and are currently under review by AniHatid admin staff.'
                                      : (l10n == null ? 'Welcome, $roleName! Your account is approved.' : l10n.translate('welcome_farmer').replaceAll('{name}', roleName))),
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 14, color: AppColors.textMuted, height: 1.4),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Padding(
                        padding: const EdgeInsets.only(top: 24.0, bottom: 32.0),
                        child: ElevatedButton(
                          // Back to the login screen that opened the sign-up.
                          onPressed: () => AuthenticationScreen.backToLogin(context),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryColor,
                            minimumSize: const Size(double.infinity, 56),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Text(
                            'Proceed to Log In',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
