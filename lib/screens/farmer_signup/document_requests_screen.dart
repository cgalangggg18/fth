import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../localization/app_phrases.dart';
import '../../services/document_requests_service.dart';
import '../../widgets/document_source_picker.dart';
import '../../widgets/signup_style.dart';

/// Documents Staff asked the farmer for after sign-up. The farmer may not
/// be able to log in yet, so the screen asks for the username and password
/// (filled in when opened from the login screen).
class DocumentRequestsScreen extends StatefulWidget {
  final String? username;
  final String? password;

  const DocumentRequestsScreen({super.key, this.username, this.password});

  @override
  State<DocumentRequestsScreen> createState() => _DocumentRequestsScreenState();
}

class _DocumentRequestsScreenState extends State<DocumentRequestsScreen> {
  static const Color _green = Color(0xFF2E7D32);
  static final DateFormat _day = DateFormat('MMM d, yyyy');

  late final TextEditingController _username = TextEditingController(text: widget.username ?? '');
  late final TextEditingController _password = TextEditingController(text: widget.password ?? '');
  bool _hidePassword = true;
  bool _loading = false;
  String? _error;

  /// Null until the requests were loaded once.
  List<DocumentRequest>? _requests;
  final Set<int> _sending = {};
  final Set<int> _sent = {};

  bool get _hasCredentials => (widget.username ?? '').trim().isNotEmpty && (widget.password ?? '').isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (_hasCredentials) _load();
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_username.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = context.tr('Enter your username and password.'));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    final r = await DocumentRequestsService.list(_username.text, _password.text);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (r.success) {
        _requests = r.data;
        _sent.clear();
      } else {
        _error = r.error;
      }
    });
  }

  Future<void> _upload(DocumentRequest request) async {
    final picked = await DocumentSourcePicker.pick(context, title: request.label, accentColor: _green);
    if (picked == null || !mounted) return;
    setState(() => _sending.add(request.requestId));
    final r = await DocumentRequestsService.submit(_username.text, _password.text, request.requestId, picked.path);
    if (!mounted) return;
    setState(() {
      _sending.remove(request.requestId);
      if (r.success) _sent.add(request.requestId);
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(r.success ? context.tr('Sent to Staff. They will review it.') : context.tr(r.error!)),
      backgroundColor: r.success ? _green : Colors.red.shade700,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final requests = _requests;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: signUpAppBar(context, accent: _green, role: 'Farmer', stepText: 'Requested documents'),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SignUpTitle(
              'Documents Staff asked for',
              'Staff may ask for a clearer or missing document while they review your registration. Upload it here.',
            ),
            if (!_hasCredentials || requests == null) ...[
              SignUpLabeled(
                label: 'Username',
                child: TextField(
                  controller: _username,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: SignUpStyle.decoration(accent: _green, hint: context.tr('e.g. juan_farmer')),
                ),
              ),
              SignUpLabeled(
                label: 'Password',
                child: TextField(
                  controller: _password,
                  obscureText: _hidePassword,
                  onSubmitted: (_) => _load(),
                  decoration: SignUpStyle.decoration(
                    accent: _green,
                    suffix: IconButton(
                      icon: Icon(_hidePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                      onPressed: () => setState(() => _hidePassword = !_hidePassword),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: _loading ? null : _load,
                style: SignUpStyle.button(_green),
                child: _loading
                    ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const TrText('Check requests', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            ] else if (_loading)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator(color: _green))),
            if (_error != null) ...[
              const SizedBox(height: 16),
              TrText(_error!, style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
            ],
            if (requests != null && !_loading) ...[
              const SizedBox(height: 16),
              if (requests.isEmpty)
                _note(Icons.check_circle_outline, 'Staff have not asked for any documents. Wait for your mailed verification code.')
              else
                for (final r in requests) _card(r),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh, color: _green),
                label: const TrText('Check again', style: TextStyle(color: _green, fontWeight: FontWeight.bold)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _note(IconData icon, String text) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.pale(const Color(0xFFE8F5E9)), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(icon, color: _green),
          const SizedBox(width: 12),
          Expanded(child: TrText(text)),
        ]),
      );

  Widget _card(DocumentRequest r) {
    final sending = _sending.contains(r.requestId);
    final sent = _sent.contains(r.requestId);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: sent ? _green : Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(sent ? Icons.check_circle : Icons.description_outlined, color: _green),
            const SizedBox(width: 10),
            Expanded(child: TrText(r.label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
          ]),
          if (r.requestedAt != null) ...[
            const SizedBox(height: 4),
            TrText('Asked on {date}', values: {'date': _day.format(r.requestedAt!)}, style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
          ],
          if (r.message.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('“${r.message}”', style: const TextStyle(fontStyle: FontStyle.italic)),
          ],
          const SizedBox(height: 12),
          if (sent)
            const TrText('Sent to Staff', style: TextStyle(color: _green, fontWeight: FontWeight.bold))
          else
            OutlinedButton.icon(
              onPressed: sending ? null : () => _upload(r),
              style: OutlinedButton.styleFrom(foregroundColor: _green, side: const BorderSide(color: _green)),
              icon: sending
                  ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2, color: _green))
                  : const Icon(Icons.upload_file),
              label: TrText(sending ? 'Uploading...' : 'Upload document'),
            ),
        ],
      ),
    );
  }
}
