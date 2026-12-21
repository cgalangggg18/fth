import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../localization/app_phrases.dart';
import '../services/farmer_insights_service.dart';

/// The crop type's typical seasons in Central Luzon (capstone ticket 08),
/// beside the Farmer's own calendar while they plan. Always with the
/// server's disclaimer: planning only, never a guarantee of yield.
class RegionalCalendarCard extends StatefulWidget {
  final int cropTypeId;

  const RegionalCalendarCard({super.key, required this.cropTypeId});

  @override
  State<RegionalCalendarCard> createState() => _RegionalCalendarCardState();
}

class _RegionalCalendarCardState extends State<RegionalCalendarCard> {
  late final Future<RegionalCalendar?> _calendar = FarmerAccountService.regionalCalendar(widget.cropTypeId);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<RegionalCalendar?>(
      future: _calendar,
      builder: (context, snap) {
        final cal = snap.data;
        if (cal == null || cal.seasons.isEmpty) return const SizedBox.shrink();
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.pale(const Color(0xFFF1F8E9)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFC5E1A5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.calendar_month_outlined, size: 18, color: Color(0xFF2E7D32)),
                  SizedBox(width: 6),
                  Expanded(
                    child: TrText('Typical seasons in Central Luzon', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              for (final s in cal.seasons)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    [
                      if (s.summary != null) s.summary!,
                      if (s.availability != null) s.availability!,
                      if (s.source != null) '(${s.source})',
                    ].join(' '),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              const SizedBox(height: 6),
              Text(cal.disclaimer, style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
            ],
          ),
        );
      },
    );
  }
}
