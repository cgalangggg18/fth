import 'dart:async';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../../localization/app_localizations.dart';
import '../../services/auth_service.dart';

/// The message for a failed account request, in the user's language.
/// Connection problems have their own translated texts; anything else is
/// shown in the server's own words ([message]).
String authFailureText(BuildContext context, AuthFailure failure, String message) {
  switch (failure) {
    case AuthFailure.serverStarting:
      return context.loc('login_server_starting');
    case AuthFailure.noInternet:
      return context.loc('login_no_internet');
    case AuthFailure.serverError:
      return context.loc('login_server_error');
    case AuthFailure.invalidPhone:
      return context.loc('verify_phone_error');
    default:
      return message.isNotEmpty ? message : context.loc('login_server_error');
  }
}

/// "Request a new code" on the verification screens.
///
/// Codes are not sent by SMS: the AniHatid team reviews the request and mails a
/// new code, so this button only files that request. After a request went
/// out it rests for 60 seconds so it is not sent again by accident.
class RequestNewCodeButton extends StatefulWidget {
  const RequestNewCodeButton({
    super.key,
    required this.color,
    required this.onConfirm,
    required this.onSend,
    this.cooldown = const Duration(seconds: 60),
  });

  /// The screen's theme colour (farmer green or buyer orange).
  final Color color;

  /// Asks the user "Request a new code?". Returns false when the user
  /// cancelled, so nothing is sent.
  final Future<bool> Function() onConfirm;

  /// Sends the request to the server.
  final Future<AccountActionResult> Function() onSend;

  final Duration cooldown;

  @override
  State<RequestNewCodeButton> createState() => _RequestNewCodeButtonState();
}

class _RequestNewCodeButtonState extends State<RequestNewCodeButton> {
  bool _sending = false;
  int _secondsLeft = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _secondsLeft = widget.cooldown.inSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _secondsLeft--);
      if (_secondsLeft <= 0) timer.cancel();
    });
  }

  Future<void> _request() async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await widget.onConfirm();
    if (!confirmed || !mounted) return;

    setState(() => _sending = true);
    final result = await widget.onSend();
    if (!mounted) return;
    setState(() => _sending = false);

    if (result.success) {
      _startCooldown();
      messenger.showSnackBar(
        SnackBar(
          content: Text(context.loc('request_code_sent')),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text(authFailureText(context, result.failure, result.message)),
          backgroundColor: Colors.red.shade700,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _secondsLeft > 0;
    final label = waiting
        ? context.loc('request_new_code_wait').replaceAll('{seconds}', '$_secondsLeft')
        : context.loc('request_new_code');

    return TextButton(
      onPressed: (_sending || waiting) ? null : _request,
      style: TextButton.styleFrom(
        foregroundColor: widget.color,
        minimumSize: const Size(double.infinity, 48),
      ),
      child: _sending
          ? SizedBox(
              height: 18,
              width: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: widget.color),
            )
          : Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
    );
  }
}

/// Asks "Request a new code?" and warns that the old code stops working.
/// With [askName] it also asks for the first and last name (farmers: the
/// server finds the account by phone number and name).
///
/// Returns null when the user cancelled; otherwise the names typed (empty
/// strings when [askName] is false).
Future<({String firstName, String lastName})?> confirmNewCodeRequest(
  BuildContext context, {
  required Color color,
  bool askName = false,
  String firstName = '',
  String lastName = '',
}) {
  return showDialog<({String firstName, String lastName})>(
    context: context,
    builder: (_) => _NewCodeDialog(
      color: color,
      askName: askName,
      firstName: firstName,
      lastName: lastName,
    ),
  );
}

class _NewCodeDialog extends StatefulWidget {
  const _NewCodeDialog({
    required this.color,
    required this.askName,
    required this.firstName,
    required this.lastName,
  });

  final Color color;
  final bool askName;
  final String firstName;
  final String lastName;

  @override
  State<_NewCodeDialog> createState() => _NewCodeDialogState();
}

class _NewCodeDialogState extends State<_NewCodeDialog> {
  late final TextEditingController _first = TextEditingController(text: widget.firstName);
  late final TextEditingController _last = TextEditingController(text: widget.lastName);
  bool _showNameError = false;

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    super.dispose();
  }

  void _confirm() {
    final first = _first.text.trim();
    final last = _last.text.trim();
    if (widget.askName && (first.isEmpty || last.isEmpty)) {
      setState(() => _showNameError = true);
      return;
    }
    Navigator.pop(context, (firstName: first, lastName: last));
  }

  InputDecoration _decoration(String label) {
    return InputDecoration(
      labelText: label,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: widget.color, width: 2),
      ),
      floatingLabelStyle: TextStyle(color: widget.color),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(context.loc('request_new_code_title')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.loc('request_new_code_body')),
          if (widget.askName) ...[
            const SizedBox(height: 16),
            Text(
              context.loc('request_new_code_names'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _first,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: _decoration(context.loc('first_name')),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _last,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _confirm(),
              decoration: _decoration(context.loc('last_name')),
            ),
            if (_showNameError) ...[
              const SizedBox(height: 8),
              Text(
                context.loc('name_required'),
                style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
              ),
            ],
          ],
        ],
      ),
      actionsOverflowButtonSpacing: 4,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(foregroundColor: AppColors.ink(Colors.grey.shade700), minimumSize: const Size(64, 48)),
          child: Text(context.loc('cancel')),
        ),
        ElevatedButton(
          onPressed: _confirm,
          style: ElevatedButton.styleFrom(
            backgroundColor: widget.color,
            foregroundColor: Colors.white,
            minimumSize: const Size(64, 48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          child: Text(context.loc('send_request')),
        ),
      ],
    );
  }
}

/// The "Mobile number used at sign-up" box shown on the verification
/// screens when the number is not known (for example the user came from
/// the login screen, where only the username is typed).
class SignUpPhoneField extends StatelessWidget {
  const SignUpPhoneField({
    super.key,
    required this.controller,
    required this.color,
    this.onChanged,
  });

  final TextEditingController controller;
  final Color color;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.loc('verify_phone_label'),
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.text),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumber],
          textInputAction: TextInputAction.next,
          onChanged: onChanged,
          decoration: InputDecoration(
            hintText: '09XXXXXXXXX',
            prefixIcon: Icon(Icons.phone_android, color: color),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: color, width: 2),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          ),
        ),
      ],
    );
  }
}
