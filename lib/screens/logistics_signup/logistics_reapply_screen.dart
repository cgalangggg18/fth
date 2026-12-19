import 'dart:io';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../localization/app_phrases.dart';
import '../../services/registration_service.dart';
import '../../widgets/document_source_picker.dart';
import 'logistics_register_screen.dart';

/// A logistics company whose application was rejected sends the 7 documents
/// again (POST /api/movers/v2/reapply/) with its username and password. The
/// AniHatid team then reviews it again and mails a new code.
///
/// The server only accepts this after a rejection whose documents were
/// removed; any other case answers with a clear message.
class LogisticsReapplyScreen extends StatefulWidget {
  final String? username;
  final String? password;

  const LogisticsReapplyScreen({super.key, this.username, this.password});

  @override
  State<LogisticsReapplyScreen> createState() => _LogisticsReapplyScreenState();
}

class _LogisticsReapplyScreenState extends State<LogisticsReapplyScreen> {
  static const Color _blue = Color(0xFF0277BD);
  static const Color _lightBlue = Color(0xFFE1F5FE);
  static final docs = LogisticsDocs.all;

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _username = TextEditingController(text: widget.username ?? '');
  late final TextEditingController _password = TextEditingController(text: widget.password ?? '');
  bool _hidePassword = true;
  final List<String?> _paths = List<String?>.filled(LogisticsDocs.all.length, null);
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _pick(int i) async {
    final picked = await DocumentSourcePicker.pick(context, title: context.tr(docs[i].label), accentColor: _blue);
    if (picked == null || !mounted) return;
    setState(() {
      _paths[i] = picked.path;
      _error = null;
    });
  }

  Future<void> _send() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final missing = [for (int i = 0; i < docs.length; i++) if (_paths[i] == null) context.tr(docs[i].label)];
    if (missing.isNotEmpty) {
      setState(() => _error = context.trf('Add a photo of: {docs}.', {'docs': missing.join(', ')}));
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final ok = await RegistrationService.reapplyMover(
      username: _username.text.trim(),
      password: _password.text,
      paths: _paths,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (!ok) {
      setState(() => _error = RegistrationService.lastError ?? 'Couldn\'t send the documents. Please try again.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const TrText('Documents sent'),
        content: const TrText(
          'The AniHatid team will review your application again. When it is approved, they mail you a new verification code.',
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _blue, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx),
            child: const TrText('OK'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_sending,
      child: Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.text,
          elevation: 0,
          title: const TrText('Send new documents', style: TextStyle(color: _blue, fontWeight: FontWeight.bold)),
        ),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.pale(_lightBlue), borderRadius: BorderRadius.circular(12)),
                    child: const TrText(
                      'If your logistics application was rejected, send all 7 documents again here. '
                      'Use the username and password you signed up with.',
                      style: TextStyle(fontSize: 13, color: _blue),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _username,
                    decoration: InputDecoration(
                      labelText: context.tr('Username'),
                      prefixIcon: const Icon(Icons.alternate_email, color: _blue),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    validator: (v) => (v ?? '').trim().isEmpty ? context.tr('Required') : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _password,
                    obscureText: _hidePassword,
                    decoration: InputDecoration(
                      labelText: context.tr('Password'),
                      prefixIcon: const Icon(Icons.lock_outline, color: _blue),
                      suffixIcon: IconButton(
                        icon: Icon(_hidePassword ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setState(() => _hidePassword = !_hidePassword),
                      ),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    validator: (v) => (v ?? '').isEmpty ? context.tr('Required') : null,
                  ),
                  const SizedBox(height: 18),
                  for (int i = 0; i < docs.length; i++)
                    Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: _paths[i] != null ? _blue : Colors.grey.shade300, width: _paths[i] != null ? 2 : 1),
                      ),
                      child: ListTile(
                        onTap: _sending ? null : () => _pick(i),
                        leading: _paths[i] == null
                            ? CircleAvatar(backgroundColor: AppColors.pale(_lightBlue), child: Icon(Icons.add_a_photo_outlined, color: _blue))
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: kIsWeb
                                      ? Image.network(_paths[i]!, fit: BoxFit.cover)
                                      : Image.file(File(_paths[i]!), fit: BoxFit.cover),
                                ),
                              ),
                        title: TrText(docs[i].label, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: TrText(_paths[i] == null ? docs[i].hint : 'Added. Tap to change.'),
                        trailing: Icon(
                          _paths[i] == null ? Icons.chevron_right : Icons.check_circle,
                          color: _paths[i] == null ? Colors.grey : Colors.green,
                        ),
                      ),
                    ),
                  if (_error != null)
                    Container(
                      margin: const EdgeInsets.only(top: 6, bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: AppColors.pale(Colors.red.shade50), borderRadius: BorderRadius.circular(12)),
                      child: TrText(_error!, style: TextStyle(color: AppColors.ink(Colors.red.shade800))),
                    ),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: _sending ? null : _send,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _blue,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 54),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _sending
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const TrText('Send documents', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
