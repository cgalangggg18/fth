import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../localization/app_phrases.dart';
import '../../services/logistics_service.dart';

/// Opens Google Maps (or the phone's browser) with driving directions from
/// where the driver is now.
///
/// The server sends addresses as text, not map coordinates, so Maps looks
/// each address up by name. Barangay-level addresses usually land close; the
/// driver should still check the pin before leaving.
class LogisticsNavigation {
  LogisticsNavigation._();

  /// Google Maps takes at most this many stops between start and end in a
  /// link (it ignores the rest).
  static const int maxWaypoints = 9;

  /// The address as Maps should search for it.
  static String place(LogisticsAddress address) {
    final line = address.oneLine;
    return line.toLowerCase().contains('philippines') ? line : '$line, Philippines';
  }

  /// A Google Maps directions link through [stops], in order. The last stop
  /// is the destination. Null when there are no stops.
  static Uri? directionsUri(List<String> stops) {
    final cleaned = <String>[];
    for (final s in stops) {
      final t = s.trim();
      // The same address twice in a row (two orders from one farm) is one stop.
      if (t.isNotEmpty && (cleaned.isEmpty || cleaned.last != t)) cleaned.add(t);
    }
    if (cleaned.isEmpty) return null;
    final destination = cleaned.last;
    var waypoints = cleaned.sublist(0, cleaned.length - 1);
    if (waypoints.length > maxWaypoints) waypoints = waypoints.sublist(0, maxWaypoints);
    return Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': destination,
      if (waypoints.isNotEmpty) 'waypoints': waypoints.join('|'),
      'travelmode': 'driving',
    });
  }

  /// The stops of a trip: every pickup farm first (in the trip's order, each
  /// farm once), then every drop-off in the trip's drop-off order.
  static List<String> tripStops(List<LogisticsDelivery> deliveries) {
    final pickups = <String>[];
    for (final d in deliveries) {
      final p = d.pickup;
      if (p == null) continue;
      final text = place(p);
      if (!pickups.contains(text)) pickups.add(text);
    }
    return [
      ...pickups,
      for (final d in deliveries)
        if (d.destination != null) place(d.destination!),
    ];
  }

  /// Opens directions through [stops]. Shows a short message when there is
  /// no address or no app can open the link.
  static Future<void> open(BuildContext context, List<String> stops) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final noAddress = context.tr('There is no address to navigate to.');
    final failed = context.tr('Couldn\'t open Maps. Check that Google Maps or a browser is installed.');
    final uri = directionsUri(stops);
    if (uri == null) {
      messenger?.showSnackBar(SnackBar(content: Text(noAddress)));
      return;
    }
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened) {
      try {
        opened = await launchUrl(uri);
      } catch (_) {
        opened = false;
      }
    }
    if (!opened) messenger?.showSnackBar(SnackBar(content: Text(failed)));
  }
}
