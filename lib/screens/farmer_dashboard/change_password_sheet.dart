import 'dart:async';
import 'package:farmm/theme/app_theme.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../services/api_constants.dart';
import '../../services/auth_service.dart';
import '../../utils/password_validator.dart';
import '../../widgets/password_strength_indicator.dart';
import 'form_back_guard.dart';
import '../../localization/app_phrases.dart';

// "Change password" for the farmer profile.
// The server (POST /api/farmers/v2/me/password/) checks the current password
// itself and allows only 10 tries per hour, so this sheet shows the server's
// own answers under the field they belong to.

/// What the server said about a password change.
class PasswordChangeResult {
  final bool success;

  /// Problem with the current password (e.g. "The current password is incorrect.").
  final String? currentPasswordError;

  /// Problem with the new password (e.g. "This password is too common.").
  final String? newPasswordError;

  /// Any other problem: too many tries, no connection, session expired.
  final String? message;

  const PasswordChangeResult({
    required this.success,
    this.currentPasswordError,
    this.newPasswordError,
    this.message,
  });
}

/// Sends the password change of the logged-in farmer to the server.
Future<PasswordChangeResult> changeFarmerPassword({
  required String currentPassword,
  required String newPassword,
}) async {
  final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/v2/me/password/');
  try {
    final response = await AuthService.sendAuthorized(
      () => http
          .post(
            url,
            headers: AuthService.authenticatedHeaders,
            body: jsonEncode({'current_password': currentPassword, 'new_password': newPassword}),
          )
          // The free server can take up to a minute to wake up.
          .timeout(const Duration(seconds: 70)),
    );

    if (response.statusCode == 200) {
      // The change signs out every other device and answers with a fresh
      // token pair for this one.
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) AuthService.keepNewTokens(decoded);
      } catch (_) {}
      return const PasswordChangeResult(success: true);
    }

    Map<String, dynamic> body = const {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {
      // Not JSON (e.g. an error page): the general messages below are used.
    }

    if (response.statusCode == 429) {
      return PasswordChangeResult(success: false, message: _tooManyTriesMessage(response, body));
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      return const PasswordChangeResult(
        success: false,
        message: 'Your session has expired. Please log out, log in again, then change your password.',
      );
    }

    final currentError = _joined(body['current_password']);
    final newError = _joined(body['new_password']);
    final other = _joined(body['detail']) ?? _joined(body['non_field_errors']);
    return PasswordChangeResult(
      success: false,
      currentPasswordError: currentError,
      newPasswordError: newError,
      message: other ??
          (currentError == null && newError == null
              ? 'The server didn\'t change your password (HTTP ${response.statusCode}). Please try again.'
              : null),
    );
  } on TimeoutException {
    return const PasswordChangeResult(
      success: false,
      message: 'The server took too long to answer. Your password was not changed. Please try again.',
    );
  } catch (e) {
    debugPrint('changeFarmerPassword failed: ${e.runtimeType}');
    return const PasswordChangeResult(
      success: false,
      message: 'Couldn\'t reach the server, so your password was not changed. '
          'Check your connection and try again.',
    );
  }
}

/// A server error value (text or list of texts) as one line, or null.
String? _joined(dynamic value) {
  if (value == null) return null;
  final text = value is List ? value.map((v) => v.toString()).join(' ') : value.toString();
  return text.trim().isEmpty ? null : text.trim();
}

/// The server allows 10 password tries per hour; says how long to wait.
String _tooManyTriesMessage(http.Response response, Map<String, dynamic> body) {
  // Seconds to wait: the Retry-After header, else the number in the message
  // ("Request was throttled. Expected available in 1234 seconds.").
  var seconds = int.tryParse(response.headers['retry-after'] ?? '');
  if (seconds == null) {
    final match = RegExp(r'(\d+)\s*second').firstMatch((body['detail'] ?? '').toString());
    if (match != null) seconds = int.tryParse(match.group(1)!);
  }
  if (seconds == null || seconds <= 0) {
    return 'Too many tries. Please wait a while before trying again.';
  }
  final minutes = (seconds / 60).ceil();
  return minutes <= 1
      ? 'Too many tries. Please wait 1 minute before trying again.'
      : 'Too many tries. Please wait about $minutes minutes before trying again.';
}

/// Opens the Change password sheet. True when the password was changed.
///
/// [name] and [username] are only used to warn when the new password
/// contains them.
Future<bool> showChangePasswordSheet(BuildContext context, {String? name, String? username}) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    // Back, X or a tap outside closes it (asking first about unsaved input).
    enableDrag: false,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _ChangePasswordForm(name: name, username: username),
  );
  return changed == true;
}

class _ChangePasswordForm extends StatefulWidget {
  final String? name;
  final String? username;

  const _ChangePasswordForm({this.name, this.username});

  @override
  State<_ChangePasswordForm> createState() => _ChangePasswordFormState();
}

class _ChangePasswordFormState extends State<_ChangePasswordForm> {
  static const Color _primaryGreen = Color(0xFF4CAF50);
  static const Color _darkGreen = Color(0xFF2E7D32);

  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _showCurrent = false;
  bool _showNew = false;
  bool _showConfirm = false;
  bool _saving = false;

  String? _currentError;
  String? _newError;
  String? _confirmError;
  String? _generalError;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  bool _hasInput() => _currentCtrl.text.isNotEmpty || _newCtrl.text.isNotEmpty || _confirmCtrl.text.isNotEmpty;

  /// The name parts PasswordValidator checks the new password against.
  String get _nameAndUsername => '${widget.name ?? ''} ${widget.username ?? ''}'.trim();

  Future<void> _save() async {
    final current = _currentCtrl.text;
    final newPassword = _newCtrl.text;

    // Check everything on the phone first, so no try is wasted on the server.
    String? currentError;
    String? newError;
    String? confirmError;
    if (current.isEmpty) currentError = 'Please enter your current password.';
    newError = PasswordValidator.validatePasswordString(newPassword, name: _nameAndUsername);
    if (newError == null && newPassword == current) {
      newError = 'Your new password must be different from the current one.';
    }
    if (_confirmCtrl.text != newPassword) confirmError = 'The two new passwords are not the same.';

    setState(() {
      _currentError = currentError;
      _newError = newError;
      _confirmError = confirmError;
      _generalError = null;
    });
    if (currentError != null || newError != null || confirmError != null) return;

    setState(() => _saving = true);
    final result = await changeFarmerPassword(currentPassword: current, newPassword: newPassword);
    if (!mounted) return;

    if (result.success) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _currentError = result.currentPasswordError;
      _newError = result.newPasswordError;
      _generalError = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final form = Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: TrText(
                      'Change password',
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: context.tr('Close'),
                  // Same as Back: waits while saving, asks about unsaved input.
                  onPressed: () => Navigator.maybePop(context),
                ),
              ],
            ),
            const SizedBox(height: 4),
            TrText(
              'Use a password that only you know. You will keep using your old password '
              'until this one is saved.',
              style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.grey.shade700)),
            ),
            const SizedBox(height: 16),
            _passwordField(
              controller: _currentCtrl,
              label: 'Current password',
              shown: _showCurrent,
              onToggle: () => setState(() => _showCurrent = !_showCurrent),
              error: _currentError,
              action: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            _passwordField(
              controller: _newCtrl,
              label: 'New password',
              shown: _showNew,
              onToggle: () => setState(() => _showNew = !_showNew),
              error: _newError,
              action: TextInputAction.next,
              // The strength list below follows every key press.
              onChanged: (_) => setState(() {}),
            ),
            PasswordStrengthIndicator(password: _newCtrl.text, name: _nameAndUsername),
            const SizedBox(height: 12),
            _passwordField(
              controller: _confirmCtrl,
              label: 'Type the new password again',
              shown: _showConfirm,
              onToggle: () => setState(() => _showConfirm = !_showConfirm),
              error: _confirmError,
              action: TextInputAction.done,
              onSubmitted: (_) => _saving ? null : _save(),
            ),
            const SizedBox(height: 20),
            if (_generalError != null) ...[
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.error_outline, color: Colors.redAccent, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TrText(
                        _generalError!,
                        style: const TextStyle(fontSize: 12, color: Colors.red, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _primaryGreen,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 50),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : const TrText(
                        'Save new password',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
    return FormBackGuard(isSheet: true, saving: _saving, hasChanges: _hasInput, child: form);
  }

  Widget _passwordField({
    required TextEditingController controller,
    required String label,
    required bool shown,
    required VoidCallback onToggle,
    required String? error,
    required TextInputAction action,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
  }) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color),
        );

    return TextField(
      controller: controller,
      obscureText: !shown,
      enabled: !_saving,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: action,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        labelText: context.tr(label),
        errorText: error,
        errorMaxLines: 4,
        prefixIcon: const Icon(Icons.lock_outline, color: _primaryGreen),
        suffixIcon: IconButton(
          icon: Icon(shown ? Icons.visibility_off_outlined : Icons.visibility_outlined),
          tooltip: shown ? 'Hide password' : 'Show password',
          onPressed: onToggle,
        ),
        border: border(const Color(0xFFD0D7DE)),
        focusedBorder: border(_darkGreen),
      ),
    );
  }
}
