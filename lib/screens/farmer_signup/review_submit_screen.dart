import 'package:flutter/material.dart';
import '../../localization/app_phrases.dart';
import '../../services/phone_check.dart';
import '../../widgets/help_sheet.dart';
import '../../widgets/signup_style.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:provider/provider.dart';
import '../../localization/app_localizations.dart';
import '../../providers/farmer_registration_provider.dart';
import '../../services/registration_service.dart';
import '../../services/api_constants.dart';
import '../../utils/number_input.dart';
import '../authentication_screen.dart';
import 'mailbox_verification_screen.dart';

class ReviewSubmitScreen extends StatefulWidget {
  const ReviewSubmitScreen({super.key});

  @override
  State<ReviewSubmitScreen> createState() => _ReviewSubmitScreenState();
}

class _ReviewSubmitScreenState extends State<ReviewSubmitScreen> {
  bool _isSubmitting = false;

  Future<void> _handleSubmit(FarmerRegistrationProvider provider) async {
    final missingDocs = provider.model.missingDocumentTypes;
    debugPrint('[FarmerReview] document paths by type: ${provider.model.documentPathsByType}');
    if (missingDocs.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('All 5 documents are required. Missing: ${missingDocs.join(', ')}'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (!provider.model.isComplete) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please complete all required fields and upload all documents.')),
      );
      return;
    }
    // Last check before sending: the farm size must still be 0.1 to 1000 hectares.
    if (FarmSizeInput.check(provider.model.farmSize) != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.translate('farm_size_invalid')),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    // No SMS code is sent: the FTH team reviews the registration and mails
    // the verification code.
    bool success = await RegistrationService.submitRegistration(
      role: 'Farmer',
      data: provider.model.toJson(),
    );
    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (success) {
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => MailboxVerificationScreen(
              phoneNumber: provider.model.phoneNumber,
            ),
          ),
        );
      }
    } else {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        // In development mode with placeholder URL, we still proceed
        if (ApiConstants.baseUrl.contains('example.com')) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => MailboxVerificationScreen(
                phoneNumber: provider.model.phoneNumber,
              ),
            ),
          );
        } else {
          String errorMsg = RegistrationService.lastError ?? l10n.translate('registration_failed');
          if (RegistrationService.isPhoneTaken(errorMsg)) {
            PhoneCheck.markUsed(provider.model.phoneNumber);
            _changeNumber(provider);
            return;
          }
          bool isDuplicate = errorMsg.contains('already exists') || errorMsg.contains('already registered') || errorMsg.contains('already taken');

          showDialog(
            context: context,
            builder: (dialogContext) => AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Text(isDuplicate ? 'Account Already Exists' : l10n.translate('registration_failed')),
              content: SingleChildScrollView(
                child: Text(errorMsg),
              ),
              actions: [
                if (isDuplicate)
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2E7D32),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      // Back to the login screen that opened the sign-up, so
                      // Back from there still goes to the role choice.
                      AuthenticationScreen.backToLogin(context);
                    },
                    child: const Text('Go to Log In', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
        }
      }
    }
  }

  /// Somebody took the number since the first step (or it could not be
  /// checked then). The farmer changes it here, so nothing typed is lost.
  Future<void> _changeNumber(FarmerRegistrationProvider provider) async {
    final model = provider.model;
    final number = await showDialog<String>(
      context: context,
      builder: (_) => _ChangeNumberDialog(current: model.phoneNumber),
    );
    if (number == null || !mounted) return;
    provider.updateAccountDetails(
      phoneNumber: number,
      email: model.email,
      username: model.username,
      password: model.password,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final provider = Provider.of<FarmerRegistrationProvider>(context);
    final model = provider.model;

    // Going back while the application is being sent would hide the result,
    // so back is blocked until the server answers.
    return PopScope(
      canPop: !_isSubmitting,
      child: Scaffold(
      appBar: signUpAppBar(
        context,
        accent: const Color(0xFF2E7D32),
        role: 'Farmer',
        step: 5,
        total: 5,
        onBack: () {
          if (!_isSubmitting) Navigator.maybePop(context);
        },
        onHelp: () => showHelpSheet(context, topic: 'signup'),
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SignUpStepBar(step: 5, total: 5, accent: Color(0xFF2E7D32)),
                SignUpTitle(l10n.translate('review_submit'), l10n.translate('review_submit_sub')),
                
                // ROLE Section
                _buildSectionHeader(l10n.translate('role')),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: const Color(0xFF2E7D32),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.agriculture, color: Colors.white),
                      ),
                      const SizedBox(width: 16),
                      Text(l10n.translate('step_farmers'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // PERSONAL INFO Section
                _buildSectionHeader(l10n.translate('personal_info')),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Column(
                    children: [
                      _buildReviewRow(l10n.translate('name'), model.fullName),
                      if (model.dateOfBirth.isNotEmpty) _buildReviewRow(l10n.translate('dob'), model.dateOfBirth),
                      _buildReviewRow(l10n.translate('mobile_number'), model.phoneNumber),
                      _buildReviewRow(l10n.translate('street_address'), '${model.userHouseNumber}, ${model.userStreetAddress}, ${model.userBarangay}, ${model.userMunicipality}, ${model.userProvince}, ${model.userRegion}, ${model.userCountry} ${model.userPostalCode}'),
                      _buildReviewRow(l10n.translate('farm_location'), '${model.farmHouseNumber}, ${model.farmBarangay}, ${model.farmMunicipality}, ${model.farmProvince}, ${model.farmRegion}, ${model.farmCountry} ${model.farmPostalCode}'),
                      _buildReviewRow(l10n.translate('farm_size'), '${model.farmSize} ${l10n.translate('hectares_label')}'),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // DOCUMENTS Section
                _buildSectionHeader(l10n.translate('documents')),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Column(
                    children: [
                      _buildDocumentRow(l10n.translate('utility_bill'), model.utilityBillUploaded, l10n),
                      _buildDocumentRow(l10n.translate('valid_id'), model.validIDUploaded, l10n),
                      _buildDocumentRow(l10n.translate('owners_address'), model.ownersAddressDocUploaded, l10n),
                      _buildDocumentRow(l10n.translate('farm_ownership_docs'), model.ownershipDocsUploaded, l10n),
                      _buildDocumentRow(l10n.translate('profile_photo'), model.profilePhotoUploaded, l10n),
                    ],
                  ),
                ),

                const SizedBox(height: 40),
                ElevatedButton(
                  onPressed: _isSubmitting ? null : () => _handleSubmit(provider),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2E7D32),
                    minimumSize: const Size(double.infinity, 56),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : Text(l10n.translate('submit_application'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
                ),
                const SizedBox(height: 16),
                Center(
                  child: TextButton(
                    onPressed: () => Navigator.maybePop(context),
                    child: Text(l10n.translate('cancel'), style: const TextStyle(color: AppColors.grey)),
                  ),
                ),
              ],
            ),
          ),
          if (_isSubmitting)
            Container(
              color: Colors.black26,
              child: const Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    String capitalizedTitle = title.isEmpty ? title : title[0].toUpperCase() + title.substring(1).toLowerCase();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Text(capitalizedTitle, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.text)),
    );
  }

  Widget _buildReviewRow(String label, String value) {
    String capitalizedLabel = label.isEmpty ? label : label[0].toUpperCase() + label.substring(1).toLowerCase();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(capitalizedLabel, style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
          ),
          Expanded(
            child: Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.text)),
          ),
        ],
      ),
    );
  }

  Widget _buildDocumentRow(String label, bool isUploaded, AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: 13, color: AppColors.textMuted))),
          Text(
            isUploaded ? l10n.translate('uploaded') : l10n.translate('not_uploaded'),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: isUploaded ? const Color(0xFF2E7D32) : Colors.red,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Change number" at the end of the sign-up. Returns the new number.
class _ChangeNumberDialog extends StatefulWidget {
  final String current;

  const _ChangeNumberDialog({required this.current});

  @override
  State<_ChangeNumberDialog> createState() => _ChangeNumberDialogState();
}

class _ChangeNumberDialogState extends State<_ChangeNumberDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _number = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const TrText('Change number'),
        content: Form(
          key: _formKey,
          child: TextFormField(
            controller: _number,
            keyboardType: TextInputType.phone,
            inputFormatters: SignUpStyle.mobileDigits,
            autovalidateMode: AutovalidateMode.always,
            decoration: SignUpStyle.decoration(accent: const Color(0xFF2E7D32), hint: context.tr('e.g. 09171234567')),
            validator: (value) {
              final problem = SignUpStyle.checkMobile(value ?? '');
              if (problem != null) return context.tr(problem);
              return PhoneCheck.isKnownUsed(value) ? context.tr(PhoneCheck.takenMessage) : null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => AuthenticationScreen.backToLogin(context),
            child: const TrText('Log in'),
          ),
          ElevatedButton(
            onPressed: () {
              if (_formKey.currentState!.validate()) Navigator.pop(context, _number.text);
            },
            child: const TrText('Save'),
          ),
        ],
      );
}
