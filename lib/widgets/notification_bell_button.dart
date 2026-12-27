import 'package:flutter/material.dart';
import '../models/notification_model.dart';
import '../services/notification_service.dart';
import '../screens/notifications_screen.dart';
import '../localization/app_phrases.dart';

export '../screens/notifications_screen.dart' show NotificationPalette;

/// Bell with an unread badge that opens [NotificationsScreen].
///
/// Pass [onAlertSelected] to let the user jump from an alert to the right
/// place (an order or a listing); the screen pops with the alert and this
/// button hands it to the callback. Farmers use the defaults; bulk buyers
/// pass [NotificationService.buyer] and their orange palette.
class NotificationBellButton extends StatelessWidget {
  final Color iconColor;
  final ValueChanged<NotificationModel>? onAlertSelected;

  /// Whose alerts to count and show; the farmer's when null.
  final NotificationService? service;
  final NotificationPalette palette;

  const NotificationBellButton({
    super.key,
    this.iconColor = Colors.black87,
    this.onAlertSelected,
    this.service,
    this.palette = NotificationPalette.farmer,
  });

  /// Opens the notifications list; when an alert is tapped there it is
  /// handed to [onAlertSelected]. Also used by [showNewAlertsSnackBar].
  static Future<void> openList(
    BuildContext context, {
    NotificationService? service,
    NotificationPalette palette = NotificationPalette.farmer,
    ValueChanged<NotificationModel>? onAlertSelected,
  }) async {
    final selected = await Navigator.push<NotificationModel>(
      context,
      MaterialPageRoute(
        builder: (context) => NotificationsScreen(
          canOpenAlerts: onAlertSelected != null,
          service: service,
          palette: palette,
        ),
      ),
    );
    if (selected != null && context.mounted) onAlertSelected?.call(selected);
  }

  @override
  Widget build(BuildContext context) {
    final notificationService = service ?? NotificationService.instance;

    return AnimatedBuilder(
      animation: notificationService,
      builder: (context, _) {
        final unreadCount = notificationService.unreadCount;

        return Stack(
          alignment: Alignment.center,
          children: [
            IconButton(
              icon: Icon(
                unreadCount > 0 ? Icons.notifications_active_rounded : Icons.notifications_outlined,
                color: unreadCount > 0 ? palette.dark : iconColor,
                size: 24,
              ),
              tooltip: unreadCount > 0 ? 'Notifications ($unreadCount unread)' : 'Notifications',
              onPressed: () => openList(
                context,
                service: service,
                palette: palette,
                onAlertSelected: onAlertSelected,
              ),
            ),
            if (unreadCount > 0)
              Positioned(
                top: 8,
                right: 8,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: Colors.redAccent,
                      shape: BoxShape.circle,
                    ),
                    constraints: const BoxConstraints(
                      minWidth: 16,
                      minHeight: 16,
                    ),
                    child: TrText(
                      unreadCount > 9 ? '9+' : '$unreadCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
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

/// A short SnackBar for alerts that just arrived while the app is open.
/// With one alert, "View" marks it read and hands it to [onOpen]; with
/// several, "View" opens the notifications list.
void showNewAlertsSnackBar(
  BuildContext context,
  List<NotificationModel> fresh, {
  required NotificationService service,
  required NotificationPalette palette,
  required ValueChanged<NotificationModel> onOpen,
}) {
  if (fresh.isEmpty) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final single = fresh.length == 1 ? fresh.first : null;

  messenger.showSnackBar(SnackBar(
    content: Row(
      children: [
        const Icon(Icons.notifications_active_rounded, color: Colors.white, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: TrText(
            single?.title ?? '{count} new updates',
            values: {'count': fresh.length},
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
    backgroundColor: palette.dark,
    behavior: SnackBarBehavior.floating,
    duration: const Duration(seconds: 4),
    // A SnackBar with an action stays until closed unless told otherwise.
    persist: false,
    action: SnackBarAction(
      label: context.tr('View'),
      textColor: Colors.white,
      onPressed: () {
        if (!context.mounted) return;
        // Strikes and crop requests open from the list, not the dashboard.
        if (single != null && !single.opensStrikes && !single.opensCropRequests) {
          service.markAsRead(single.id);
          onOpen(single);
        } else {
          NotificationBellButton.openList(context, service: service, palette: palette, onAlertSelected: onOpen);
        }
      },
    ),
  ));
}
