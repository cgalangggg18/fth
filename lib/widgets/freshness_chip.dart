import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../localization/app_phrases.dart';
import '../models/freshness.dart';

/// "Good until Thu, Dec 24 · estimate": the harvest's last good day, in
/// green (fresh), orange (use soon) or red (past). Always says it is an
/// estimate, not proof of quality.
class FreshnessChip extends StatelessWidget {
  final Freshness? freshness;

  const FreshnessChip({super.key, required this.freshness});

  @override
  Widget build(BuildContext context) {
    final f = freshness;
    if (f == null || f.goodUntil == null) return const SizedBox.shrink();
    final Color color;
    final String text;
    final day = DateFormat('EEE, MMM d').format(f.goodUntil!);
    if (f.isPast) {
      color = Colors.red.shade700;
      text = context.trf('Past its last good day ({day})', {'day': day});
    } else if (f.useSoon) {
      color = Colors.orange.shade800;
      text = context.trf('Use soon: good until {day}', {'day': day});
    } else {
      color = const Color(0xFF2E7D32);
      text = context.trf('Good until {day}', {'day': day});
    }
    return Tooltip(
      message: context.tr('An estimate from the harvest day and the crop\'s shelf life, not proof of quality.'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.pale(color.withValues(alpha: 0.08)),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.eco_outlined, size: 15, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                '$text · ${context.tr('estimate')}',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Arrives about Thu, Dec 24, 2:45 PM (estimate)", or "the same day as
/// pickup" while only the day is known. Nothing is shown without an ETA.
class EtaLine extends StatelessWidget {
  final ServerEta? eta;
  final Color? color;

  const EtaLine({super.key, required this.eta, this.color});

  @override
  Widget build(BuildContext context) {
    final e = eta;
    if (e == null) return const SizedBox.shrink();
    final String text;
    if (e.arrivesAt != null) {
      text = context.trf('Arrives about {when}', {'when': DateFormat('EEE, MMM d, h:mm a').format(e.arrivesAt!)});
    } else {
      text = context.trf('Arrives {day}, the same day as pickup', {'day': DateFormat('EEE, MMM d').format(e.arrivesOn!)});
    }
    final minutes = e.travelMinutes;
    final drive = minutes == null
        ? ''
        : ' · ${context.trf('about {time} drive', {'time': minutes >= 60 ? '${minutes ~/ 60} h ${minutes % 60} min' : '$minutes min'})}';
    return Row(
      children: [
        Icon(Icons.schedule, size: 16, color: color ?? AppColors.textMuted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '$text$drive (${context.tr('estimate')})',
            style: TextStyle(fontSize: 12.5, color: color ?? AppColors.textMuted),
          ),
        ),
      ],
    );
  }
}
