import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/notification_model.dart';
import '../services/notification_service.dart';

/// Farmer alerts derived from real listings, orders and crop calendars.
///
/// When [canOpenAlerts] is true, tapping an alert marks it read and pops this
/// route with the [NotificationModel] so the caller (the dashboard) can open
/// the Orders tab or the listing. Otherwise tapping only marks it read.
class NotificationsScreen extends StatefulWidget {
  final bool canOpenAlerts;

  const NotificationsScreen({super.key, this.canOpenAlerts = false});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  static const Color _primaryGreen = Color(0xFF4CAF50);
  static const Color _darkGreen = Color(0xFF2E7D32);
  static const Color _lightGreenBg = Color(0xFFE8F5E9);

  final NotificationService _service = NotificationService.instance;
  bool _isRefreshing = false;

  Future<void> _refresh() async {
    final handler = _service.refreshHandler;
    if (handler == null || _isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      await handler();
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  String? _formatTimestamp(DateTime? dt) {
    if (dt == null) return null;
    final diff = DateTime.now().difference(dt);
    if (diff.isNegative) return DateFormat('MMM d').format(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('MMM d, y').format(dt);
  }

  /// Set once this screen pops with an alert, so a second quick tap can't
  /// pop again (which would close the dashboard underneath).
  bool _leaving = false;

  Future<void> _open(NotificationModel alert) async {
    if (_leaving) return;
    final opens = widget.canOpenAlerts && (alert.opensOrders || alert.opensListing);
    if (opens) _leaving = true;
    await _service.markAsRead(alert.id);
    if (!mounted || !opens) return;
    // Already closed (e.g. back pressed meanwhile): popping now would pop the
    // dashboard instead.
    if (ModalRoute.isCurrentOf(context) != true) return;
    Navigator.pop(context, alert);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF9FBF9),
      appBar: AppBar(
        title: const Text('Notifications', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          AnimatedBuilder(
            animation: _service,
            builder: (context, _) {
              if (_service.unreadCount == 0) return const SizedBox.shrink();
              return TextButton(
                onPressed: _service.markAllAsRead,
                child: const Text(
                  'Mark all read',
                  style: TextStyle(color: _darkGreen, fontWeight: FontWeight.bold, fontSize: 12),
                ),
              );
            },
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: _service,
        builder: (context, _) {
          final items = _service.notifications;
          final errors = _service.sourceErrors;
          final canRefresh = _service.refreshHandler != null;

          final list = ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            children: [
              if (errors.isNotEmpty) _buildErrorBanner(errors, canRefresh),
              if (items.isEmpty)
                _buildEmptyState()
              else
                for (final item in items) ...[
                  _buildNotificationCard(item),
                  const SizedBox(height: 8),
                ],
            ],
          );

          if (!canRefresh) return list;
          return RefreshIndicator(color: _darkGreen, onRefresh: _refresh, child: list);
        },
      ),
    );
  }

  Widget _buildErrorBanner(List<String> errors, bool canRefresh) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: Colors.amber.shade50, borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 16, color: Colors.amber.shade900),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Some alerts may be missing. ${errors.toSet().join(' ')}',
              style: TextStyle(fontSize: 11, color: Colors.amber.shade900),
            ),
          ),
          if (canRefresh)
            TextButton(
              onPressed: _isRefreshing ? null : _refresh,
              child: Text(_isRefreshing ? 'Loading…' : 'Retry'),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    final checked = _service.hasData;
    return Padding(
      padding: EdgeInsets.only(top: MediaQuery.of(context).size.height * 0.18),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(color: _lightGreenBg, shape: BoxShape.circle),
            child: Icon(
              checked ? Icons.done_all_rounded : Icons.notifications_none_rounded,
              size: 48,
              color: _darkGreen,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            checked ? 'You\'re all caught up' : 'No alerts yet',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              checked
                  ? 'New orders, sold-out or low-stock listings and harvests in the next '
                      '${NotificationService.harvestAlertDays} days will show up here.'
                  : 'Alerts appear once your listings and orders have loaded on the Home screen.',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  ({IconData icon, Color color}) _styleFor(NotificationModel n) {
    switch (n.type) {
      case AlertType.order:
        return (icon: Icons.shopping_bag_rounded, color: Colors.orange.shade800);
      case AlertType.soldOut:
        return (icon: Icons.remove_shopping_cart_rounded, color: Colors.red.shade600);
      case AlertType.lowStock:
        return (icon: Icons.inventory_2_rounded, color: Colors.amber.shade800);
      case AlertType.harvest:
        return (icon: Icons.agriculture_rounded, color: _darkGreen);
      default:
        return (icon: Icons.notifications_active_rounded, color: _primaryGreen);
    }
  }

  Widget _buildNotificationCard(NotificationModel notification) {
    final bool isUnread = !notification.isRead;
    final style = _styleFor(notification);
    final time = _formatTimestamp(notification.createdAt);
    final canOpen = widget.canOpenAlerts && (notification.opensOrders || notification.opensListing);

    return Material(
      color: isUnread ? Colors.white : Colors.white.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(notification),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isUnread ? style.color.withValues(alpha: 0.5) : Colors.grey.shade200,
              width: isUnread ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isUnread ? style.color : Colors.grey.shade100,
                  shape: BoxShape.circle,
                ),
                child: Icon(style.icon, color: isUnread ? Colors.white : Colors.grey.shade600, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            notification.title,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: isUnread ? FontWeight.bold : FontWeight.w600,
                              color: isUnread ? Colors.black87 : Colors.grey.shade800,
                            ),
                          ),
                        ),
                        if (time != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            time,
                            style: TextStyle(
                              fontSize: 10,
                              color: isUnread ? _darkGreen : Colors.grey,
                              fontWeight: isUnread ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      notification.message,
                      style: TextStyle(
                        fontSize: 12,
                        color: isUnread ? Colors.black87 : Colors.grey.shade700,
                        height: 1.3,
                      ),
                    ),
                    if (canOpen) ...[
                      const SizedBox(height: 6),
                      Text(
                        notification.opensOrders ? 'View orders ›' : 'Open listing ›',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _darkGreen),
                      ),
                    ],
                  ],
                ),
              ),
              if (isUnread) ...[
                const SizedBox(width: 8),
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(top: 4),
                  decoration: BoxDecoration(color: style.color, shape: BoxShape.circle),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
