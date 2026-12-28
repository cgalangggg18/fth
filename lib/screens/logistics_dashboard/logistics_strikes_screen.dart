import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../localization/app_phrases.dart';
import '../../services/auth_service.dart';
import '../../services/logistics_service.dart';
import 'logistics_common.dart';
import '../../widgets/ask_text_dialog.dart';
import '../../widgets/more_info.dart';
import '../../widgets/strike_card.dart';
import '../../widgets/app_header.dart';

/// The company's Violations (GET /api/movers/strikes/), newest first: giving a
/// delivery back less than 24 hours before pickup, or not showing up at the
/// farm.
class LogisticsStrikesScreen extends StatefulWidget {
  const LogisticsStrikesScreen({super.key});

  @override
  State<LogisticsStrikesScreen> createState() => _LogisticsStrikesScreenState();
}

class _LogisticsStrikesScreenState extends State<LogisticsStrikesScreen> {
  late Future<LogisticsResult<List<MoverStrike>>> _load = _fetch();

  Future<LogisticsResult<List<MoverStrike>>> _fetch() async {
    final result = await LogisticsService.instance.fetchStrikes();
    if (result.authExpired) AuthService.sessionExpired.value = true;
    return result;
  }

  /// The Violation whose review request is being sent.
  int? _sending;

  Future<void> _askReview(MoverStrike s) async {
    final id = s.id;
    if (id == null || _sending != null) return;
    final reason = await askTextDialog(
      context,
      title: 'Ask for a review',
      hint: 'Why do you think this Violation was a mistake?',
      accent: LogisticsColors.dark,
    );
    if (reason == null || !mounted) return;
    setState(() => _sending = id);
    final result = await LogisticsService.instance.askStrikeReview(id, reason);
    if (result.authExpired) AuthService.sessionExpired.value = true;
    if (!mounted) return;
    setState(() => _sending = null);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: TrText(result.success ? 'Sent. Staff will look at this Violation again.' : result.message),
        backgroundColor: result.success ? null : Colors.red.shade700,
      ));
    if (result.success) await _reload();
  }

  Future<void> _reload() async {
    setState(() => _load = _fetch());
    await _load;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: pageAppBar(
          title: 'Violations',
        ),
      body: RefreshIndicator(
        color: LogisticsColors.dark,
        onRefresh: _reload,
        child: FutureBuilder<LogisticsResult<List<MoverStrike>>>(
          future: _load,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator(color: LogisticsColors.dark));
            }
            final result = snap.data;
            final strikes = result?.data;
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 14),
                  child: MoreInfo(
                    summary: 'When is a Violation recorded?',
                    icon: Icons.help_outline,
                    color: LogisticsColors.dark,
                    details: [
                      'A Violation is recorded when you give a delivery back less than 24 hours before its pickup date, '
                          'or when you don\'t show up at the farm. Buyers and farmers count on you, so keep them low.',
                    ],
                  ),
                ),
                if (result == null || !result.success || strikes == null)
                  EmptyState(
                    icon: Icons.cloud_off_outlined,
                    title: 'Couldn\'t load your Violations',
                    message: result?.message ?? 'Please try again.',
                  )
                else if (strikes.isEmpty)
                  const EmptyState(
                    icon: Icons.verified_outlined,
                    title: 'No Violations',
                    message: 'Your company has a clean record.',
                  )
                else ...[
                  TrText(
                    '{count} Violations',
                    values: {'count': strikes.where((s) => !s.removed).length},
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  for (final s in strikes)
                    StrikeCard(
                      strike: s,
                      accent: LogisticsColors.dark,
                      sending: _sending != null && _sending == s.id,
                      onAskReview: () => _askReview(s),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
