import 'dart:convert';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../localization/app_phrases.dart';
import '../services/api_constants.dart';
import '../services/api_errors.dart';
import '../services/auth_service.dart';
import '../services/phone_alerts.dart';
import 'ratings/rate_orders_screen.dart' show ratingAccent;

// Text messages (capstone ticket 15) and phone notifications (ticket 35),
// the same routes under every role:
//
//   GET/PUT {role}/sms-settings/    {"enabled", "language", "kinds", ...}
//   GET/PUT {role}/push-settings/   {"enabled", "devices", "push_available"}

class SmsKind {
  final String kind;
  final String label;
  const SmsKind(this.kind, this.label);
}

class SmsSettings {
  final bool enabled;
  final Set<String> kinds;
  final List<SmsKind> available;
  final String? phone;
  final bool phoneVerified;

  const SmsSettings({
    this.enabled = false,
    this.kinds = const {},
    this.available = const [],
    this.phone,
    this.phoneVerified = false,
  });

  static SmsSettings fromJson(dynamic json) {
    if (json is! Map) return const SmsSettings();
    final kinds = json['kinds'];
    final available = json['available_kinds'];
    return SmsSettings(
      enabled: json['enabled'] == true,
      kinds: {if (kinds is List) for (final k in kinds) '$k'},
      available: [
        if (available is List)
          for (final a in available)
            if (a is Map && a['kind'] is String) SmsKind(a['kind'] as String, a['label'] is String ? a['label'] as String : a['kind'] as String),
      ],
      phone: json['phone_number'] is String ? json['phone_number'] as String : null,
      phoneVerified: json['phone_verified'] == true,
    );
  }
}

class _Api {
  static const Duration _timeout = Duration(seconds: 30);
  static Uri _url(String path) => Uri.parse('${ApiConstants.baseUrl}${AuthService.rolePrefix}/$path');

  static Future<({dynamic data, String? error})> send(String method, String path, [Map<String, Object?>? body]) async {
    try {
      final r = await AuthService.sendAuthorized(() {
        final headers = AuthService.authenticatedHeaders;
        final Future<http.Response> request = method == 'PUT'
            ? http.put(_url(path), headers: headers, body: jsonEncode(body ?? const {}))
            : http.get(_url(path), headers: headers);
        return request.timeout(_timeout);
      });
      if (r.statusCode == 200) return (data: jsonDecode(utf8.decode(r.bodyBytes)), error: null);
      return (data: null, error: ApiErrors.fromResponse(r, 'Couldn\'t load your settings.'));
    } catch (e) {
      return (data: null, error: ApiErrors.fromException(e));
    }
  }
}

/// Profile > Text messages and notifications.
class SmsSettingsScreen extends StatefulWidget {
  const SmsSettingsScreen({super.key});

  @override
  State<SmsSettingsScreen> createState() => _SmsSettingsScreenState();
}

class _SmsSettingsScreenState extends State<SmsSettingsScreen> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  SmsSettings _sms = const SmsSettings();
  bool _pushEnabled = true;
  bool _pushAvailable = false;
  bool _barOn = PhoneAlerts.instance.enabled;

  Color get _accent => ratingAccent();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final (sms, push) = await (_Api.send('GET', 'sms-settings/'), _Api.send('GET', 'push-settings/')).wait;
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = sms.error;
      if (sms.data != null) _sms = SmsSettings.fromJson(sms.data);
      final p = push.data;
      if (p is Map) {
        _pushEnabled = p['enabled'] != false;
        _pushAvailable = p['push_available'] == true;
      }
    });
  }

  Future<void> _saveSms({bool? enabled, Set<String>? kinds}) async {
    setState(() => _saving = true);
    final r = await _Api.send('PUT', 'sms-settings/', {
      'enabled': ?enabled,
      if (kinds != null) 'kinds': kinds.toList(),
    });
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (r.data != null) _sms = SmsSettings.fromJson(r.data);
    });
    if (r.error != null) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: TrText(r.error!)));
  }

  Future<void> _savePush(bool on) async {
    setState(() => _pushEnabled = on);
    final r = await _Api.send('PUT', 'push-settings/', {'enabled': on});
    if (!mounted) return;
    if (r.error != null) {
      setState(() => _pushEnabled = !on);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: TrText(r.error!)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accent;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Colors.grey, size: 20),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
        titleSpacing: 0,
        title: TrText('Text messages and alerts', style: TextStyle(color: accent, fontWeight: FontWeight.bold)),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: accent))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) ...[
                  TrText(_error!, style: TextStyle(color: Colors.red.shade700)),
                  TextButton(onPressed: _load, child: const TrText('Try again')),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: accent,
                  value: _sms.enabled,
                  onChanged: _saving ? null : (on) => _saveSms(enabled: on),
                  title: const TrText('Text me order updates (SMS)', style: TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                    _sms.phone == null
                        ? context.tr('No phone number on your account.')
                        : _sms.phoneVerified
                            ? context.trf('Sent to {phone}. One text per update; no reply needed.', {'phone': _sms.phone})
                            : context.trf('{phone} is not verified yet, so no texts are sent.', {'phone': _sms.phone}),
                  ),
                ),
                if (_sms.enabled && _sms.available.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  TrText('Text me when…', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                  for (final k in _sms.available)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      activeColor: accent,
                      value: _sms.kinds.contains(k.kind),
                      onChanged: _saving
                          ? null
                          : (on) {
                              final kinds = {..._sms.kinds};
                              if (on == true) {
                                kinds.add(k.kind);
                              } else {
                                kinds.remove(k.kind);
                              }
                              _saveSms(kinds: kinds);
                            },
                      title: TrText(k.label),
                    ),
                ],
                const Divider(height: 32),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: accent,
                  value: _pushEnabled,
                  onChanged: _savePush,
                  title: const TrText('Phone notifications', style: TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: TrText(
                    _pushAvailable
                        ? 'Order updates show on your phone even when the app is closed.'
                        : 'Coming soon: AniHatid has not switched on phone notifications yet. The bell in the app still shows every update.',
                  ),
                ),
                if (PhoneAlerts.supported)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: accent,
                    value: _barOn,
                    onChanged: (on) async {
                      setState(() => _barOn = on);
                      await PhoneAlerts.instance.setEnabled(on);
                    },
                    title: const TrText('Show in the notification bar', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const TrText(
                      'New updates show at the top of your phone while AniHatid is open or in the background. Nothing shows once the app is closed.',
                    ),
                  ),
              ],
            ),
    );
  }
}
