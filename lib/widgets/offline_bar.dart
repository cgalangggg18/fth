import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../localization/app_phrases.dart';
import '../services/offline_cache.dart';

/// "Offline: showing saved information from 10:42 AM" at the bottom of
/// every screen while the app shows saved lists (weak signal). It goes away
/// by itself as soon as the server answers again.
class OfflineBar extends StatelessWidget {
  final Widget child;
  const OfflineBar({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DateTime?>(
      valueListenable: OfflineStatus.showingSavedFrom,
      builder: (context, savedAt, _) {
        if (savedAt == null) return child;
        final now = DateTime.now();
        final sameDay = savedAt.year == now.year && savedAt.month == now.month && savedAt.day == now.day;
        final when = sameDay ? DateFormat('h:mm a').format(savedAt) : DateFormat('MMM d, h:mm a').format(savedAt);
        return Column(
          children: [
            // The screen above no longer pads for the bottom edge: the bar does.
            Expanded(child: MediaQuery.removePadding(context: context, removeBottom: true, child: child)),
            Material(
              color: const Color(0xFF37474F),
              child: SafeArea(
                top: false,
                child: Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(
                      children: [
                        const Icon(Icons.cloud_off_rounded, color: Colors.white, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TrText(
                            'Offline: showing saved information from {time}. It updates when the signal is back.',
                            values: {'time': when},
                            style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
