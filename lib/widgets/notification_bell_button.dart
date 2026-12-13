import 'package:flutter/material.dart';
import '../models/notification_model.dart';
import '../services/notification_service.dart';
import '../screens/notifications_screen.dart';

/// Bell with an unread badge that opens [NotificationsScreen].
///
/// Pass [onAlertSelected] to let the farmer jump from an alert to the right
/// place (the Orders tab or a listing); the screen pops with the alert and
/// this button hands it to the callback.
class NotificationBellButton extends StatelessWidget {
  final Color iconColor;
  final ValueChanged<NotificationModel>? onAlertSelected;

  const NotificationBellButton({
    super.key,
    this.iconColor = Colors.black87,
    this.onAlertSelected,
  });

  Future<void> _openNotifications(BuildContext context) async {
    final selected = await Navigator.push<NotificationModel>(
      context,
      MaterialPageRoute(
        builder: (context) => NotificationsScreen(canOpenAlerts: onAlertSelected != null),
      ),
    );
    if (selected != null && context.mounted) onAlertSelected?.call(selected);
  }

  @override
  Widget build(BuildContext context) {
    final notificationService = NotificationService.instance;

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
                color: unreadCount > 0 ? const Color(0xFF2E7D32) : iconColor,
                size: 24,
              ),
              tooltip: unreadCount > 0 ? 'Notifications ($unreadCount unread)' : 'Notifications',
              onPressed: () => _openNotifications(context),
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
                    child: Text(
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
