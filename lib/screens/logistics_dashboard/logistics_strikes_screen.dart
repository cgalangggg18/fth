import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:intl/intl.dart';
import '../../localization/app_phrases.dart';
import '../../services/auth_service.dart';
import '../../services/logistics_service.dart';
import 'logistics_common.dart';

/// The company's Strikes (GET /api/movers/strikes/), newest first: giving a
/// delivery back less than 24 hours before pickup, or not showing up at the
/// farm.
class LogisticsStrikesScreen extends StatefulWidget {
  const LogisticsStrikesScreen({super.key});

  @override
  State<LogisticsStrikesScreen> createState() => _LogisticsStrikesScreenState();
}

class _LogisticsStrikesScreenState extends State<LogisticsStrikesScreen> {
  late Future<LogisticsResult<List<MoverStrike>>> _load = _fetch();
  static final DateFormat _date = DateFormat('MMM d, y');

  Future<LogisticsResult<List<MoverStrike>>> _fetch() async {
    final result = await LogisticsService.instance.fetchStrikes();
    if (result.authExpired) AuthService.sessionExpired.value = true;
    return result;
  }

  Future<void> _reload() async {
    setState(() => _load = _fetch());
    await _load;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        title: const TrText('Strikes', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
        elevation: 0.5,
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
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: AppColors.pale(LogisticsColors.light), borderRadius: BorderRadius.circular(12)),
                  child: const TrText(
                    'A Strike is recorded when you give a delivery back less than 24 hours before its pickup date, '
                    'or when you don\'t show up at the farm. Buyers and farmers count on you, so keep them low.',
                    style: TextStyle(fontSize: 13, color: LogisticsColors.dark),
                  ),
                ),
                if (result == null || !result.success || strikes == null)
                  EmptyState(
                    icon: Icons.cloud_off_outlined,
                    title: 'Couldn\'t load your Strikes',
                    message: result?.message ?? 'Please try again.',
                  )
                else if (strikes.isEmpty)
                  const EmptyState(
                    icon: Icons.verified_outlined,
                    title: 'No Strikes',
                    message: 'Your company has a clean record.',
                  )
                else ...[
                  TrText(
                    '{count} Strikes',
                    values: {'count': strikes.length},
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  for (final s in strikes)
                    Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: Colors.grey.shade200),
                      ),
                      child: ListTile(
                        leading: Icon(Icons.flag_outlined, color: AppColors.ink(Colors.red.shade600)),
                        title: TrText(s.reasonLabel, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: TrText(
                          [
                            if (s.orderId != null) context.trf('Order #{id}', {'id': s.orderId}),
                            if (s.createdAt != null) _date.format(s.createdAt!),
                            ?s.note,
                          ].join(' • '),
                        ),
                      ),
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
