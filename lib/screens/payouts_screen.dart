import 'dart:async';
import '../widgets/signup_style.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../localization/app_phrases.dart';
import '../services/auth_service.dart';
import '../services/payout_service.dart';

/// "Payouts & GCash number" for a Farmer or a Mover Manager: the GCash
/// number every Payout goes to (with a change waiting for Staff), money paid
/// out and on its way, and each Payout.
///
/// Colours come from the role's theme ([accent] and [light]).
class PayoutsScreen extends StatefulWidget {
  final PayoutRole role;
  final Color accent;
  final Color light;

  const PayoutsScreen({super.key, required this.role, required this.accent, required this.light});

  @override
  State<PayoutsScreen> createState() => _PayoutsScreenState();
}

class _PayoutsScreenState extends State<PayoutsScreen> {
  late final PayoutService _service = PayoutService.of(widget.role);
  static final NumberFormat _peso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);
  static final DateFormat _day = DateFormat('MMM d, y');

  PayoutNumber? _number;
  PayoutSummary? _summary;
  String? _error;
  bool _loading = true;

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
    final (n, p) = await (_service.fetchNumber(), _service.fetchPayouts()).wait;
    if (!mounted) return;
    if (n.authExpired || p.authExpired) AuthService.sessionExpired.value = true;
    setState(() {
      _loading = false;
      if (n.success) _number = n.data;
      if (p.success) _summary = p.data;
      _error = !n.success ? n.message : (!p.success ? p.message : null);
    });
  }

  Future<void> _editNumber() async {
    final saved = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _NumberSheet(service: _service, current: _number?.gcashNumber, accent: widget.accent),
    );
    if (saved == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: TrText(saved)));
    _load();
  }

  (Color, IconData) _statusLook(Payout p) {
    if (p.isPaidOut) return (const Color(0xFF2E7D32), Icons.check_circle_rounded);
    if (p.status == 'failed' || p.status == 'cancelled') return (Colors.red.shade700, Icons.error_outline);
    if (p.needsNumber) return (Colors.orange.shade800, Icons.phone_android);
    return (Colors.blue.shade700, Icons.schedule);
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final number = _number;
    final waitingForNumber = summary?.payouts.any((p) => p.needsNumber) ?? false;
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        title: const TrText('Payouts', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
        elevation: 0.5,
      ),
      body: RefreshIndicator(
        color: widget.accent,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            if (_loading && summary == null && number == null)
              Padding(
                padding: const EdgeInsets.only(top: 80),
                child: Center(child: CircularProgressIndicator(color: widget.accent)),
              ),
            if (_error != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.pale(Colors.red.shade50), borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: AppColors.ink(Colors.red.shade700)),
                    const SizedBox(width: 8),
                    Expanded(child: TrText(_error!, style: TextStyle(color: AppColors.ink(Colors.red.shade800)))),
                    TextButton(onPressed: _loading ? null : _load, child: const TrText('Try again')),
                  ],
                ),
              ),
            if (number != null || !_loading) ...[
              // The GCash number.
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: number?.gcashNumber == null ? Colors.orange.shade300 : Colors.grey.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: AppColors.pale(widget.light),
                          child: Icon(Icons.account_balance_wallet_outlined, color: widget.accent),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TrText('GCash payout number', style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
                              Text(
                                number?.gcashNumber ?? context.tr('Not set yet'),
                                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: number == null && _error != null ? null : _editNumber,
                          style: TextButton.styleFrom(foregroundColor: widget.accent),
                          child: TrText(number?.gcashNumber == null ? 'Add' : 'Change'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (number?.gcashNumber == null)
                      TrText(
                        waitingForNumber
                            ? 'Some payouts are waiting for this number. Add it to receive them.'
                            : 'Add the GCash number where your money should go. It takes effect at once.',
                        style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.orange.shade900)),
                      )
                    else
                      TrText(
                        'Every payout goes to this number. Changing it is checked by the AniHatid team first.',
                        style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                      ),
                    if (number?.pendingNumber != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: AppColors.pale(Colors.amber.shade50), borderRadius: BorderRadius.circular(10)),
                        child: TrText(
                          'Waiting for approval: {number}. Payouts go to your current number until then.',
                          values: {'number': number!.pendingNumber},
                          style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.amber.shade900)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (summary != null) ...[
              Row(
                children: [
                  Expanded(child: _total('Paid out', summary.paidOutTotal, const Color(0xFF2E7D32))),
                  const SizedBox(width: 10),
                  Expanded(child: _total('On the way', summary.upcomingTotal, Colors.blue.shade700)),
                ],
              ),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: TrText(
                  'PAYOUTS',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.ink(Colors.grey.shade600), letterSpacing: 1),
                ),
              ),
              if (summary.payouts.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: TrText(
                    widget.role == PayoutRole.farmer
                        ? 'No payouts yet. When a buyer pays for an order, your share is sent to your GCash number.'
                        : 'No payouts yet. When a buyer pays for an order you delivered, the delivery fee is sent to your GCash number.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                ),
              for (final p in summary.payouts)
                Builder(builder: (context) {
                  final (color, icon) = _statusLook(p);
                  final date = p.completedAt ?? p.createdAt;
                  return Card(
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: Colors.grey.shade200),
                    ),
                    child: ListTile(
                      leading: Icon(icon, color: color),
                      title: Text(_peso.format(p.amount), style: const TextStyle(fontWeight: FontWeight.bold)),
                      // The status is its own line (not a trailing label), so
                      // large text never squeezes the amount.
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              context.tr(p.kindLabel),
                              if (p.orderId != null) context.trf('Order #{id}', {'id': p.orderId}),
                              if (date != null) _day.format(date),
                            ].join(' • '),
                          ),
                          TrText(p.statusLabel, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  );
                }),
            ],
          ],
        ),
      ),
    );
  }

  Widget _total(String label, double amount, Color color) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TrText(label, style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
            const SizedBox(height: 4),
            Text(_peso.format(amount), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
          ],
        ),
      );
}

class _NumberSheet extends StatefulWidget {
  final PayoutService service;
  final String? current;
  final Color accent;

  const _NumberSheet({required this.service, required this.current, required this.accent});

  @override
  State<_NumberSheet> createState() => _NumberSheetState();
}

class _NumberSheetState extends State<_NumberSheet> {
  late final TextEditingController _number = TextEditingController(text: SignUpStyle.localMobile(widget.current));
  bool _saving = false;
  String? _error;

  /// 0917 123 4567, 09171234567, +63 917 123 4567 or 639171234567.
  static bool looksLikeGcash(String text) {
    final digits = text.replaceAll(RegExp(r'[\s\-()]'), '');
    return RegExp(r'^(\+?63|0)9\d{9}$').hasMatch(digits);
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _number.text.trim();
    if (!looksLikeGcash(text) || SignUpStyle.checkMobile(text) != null) {
      setState(() => _error = SignUpStyle.mobileError);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await widget.service.saveNumber(text);
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, result.message);
      return;
    }
    if (result.authExpired) AuthService.sessionExpired.value = true;
    setState(() {
      _saving = false;
      _error = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final changing = widget.current != null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TrText(
                changing ? 'Change GCash payout number' : 'Add GCash payout number',
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              TrText(
                changing
                    ? 'The AniHatid team checks a new number before payouts go to it.'
                    : 'Payouts go to this number. Make sure it is a GCash account in your name.',
                style: TextStyle(fontSize: 13, color: AppColors.textMuted),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _number,
                enabled: !_saving,
                keyboardType: TextInputType.phone,
                autofocus: true,
                inputFormatters: SignUpStyle.mobileDigits,
                decoration: InputDecoration(
                  labelText: context.tr('GCash mobile number'),
                  hintText: '09171234567',
                  errorText: _error == null ? null : context.tr(_error!),
                  prefixIcon: const Icon(Icons.phone_android),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.accent,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _saving
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                    : TrText(changing ? 'Ask to change' : 'Save number', style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
