import 'package:flutter/material.dart';
import 'buyer_dashboard/buyer_strikes_screen.dart';
import 'farmer_dashboard/crop_proposals_screen.dart';
import 'logistics_dashboard/logistics_strikes_screen.dart';
import 'ratings/my_ratings_screen.dart';
import 'ratings/rate_orders_screen.dart' show openRateOrder;
import '../services/map_pins_service.dart';
import '../services/ratings_service.dart' show RatingsDue;
import 'package:farmm/theme/app_theme.dart';
import '../widgets/chat/chat_widgets.dart' show ChatRoleStyle;
import 'package:intl/intl.dart';
import '../models/notification_model.dart';
import '../services/notification_service.dart';
import '../localization/app_phrases.dart';
import '../widgets/app_header.dart';

/// Colours of the notifications screen and bell: the farmer green by
/// default; the bulk buyer screens pass their orange and cream.
class NotificationPalette {
  /// Icons and the bell while there are unread alerts.
  final Color accent;

  /// Text links, times and the refresh spinner.
  final Color dark;

  /// The circle behind the empty-state icon.
  final Color light;

  /// Page background.
  final Color background;

  const NotificationPalette({
    required this.accent,
    required this.dark,
    required this.light,
    required this.background,
  });

  /// The farmer dashboard's green theme.
  static const NotificationPalette farmer = NotificationPalette(
    accent: Color(0xFF4CAF50),
    dark: Color(0xFF2E7D32),
    light: Color(0xFFE8F5E9),
    background: Color(0xFFF9FBF9),
  );

  /// The logistics dashboard's blue theme.
  static const NotificationPalette logistics = NotificationPalette(
    accent: Color(0xFF03A9F4),
    dark: Color(0xFF0277BD),
    light: Color(0xFFE1F5FE),
    background: Color(0xFFF5FAFD),
  );
}

/// In-app alerts of one role: farmer alerts from real listings, orders and
/// crop calendars, or bulk buyer order updates.
///
/// When [canOpenAlerts] is true, tapping an alert marks it read and pops this
/// route with the [NotificationModel] so the caller (the dashboard) can open
/// the order or the listing. Otherwise tapping only marks it read.
class NotificationsScreen extends StatefulWidget {
  final bool canOpenAlerts;

  /// Whose alerts to show; the farmer's when null.
  final NotificationService? service;
  final NotificationPalette palette;

  const NotificationsScreen({
    super.key,
    this.canOpenAlerts = false,
    this.service,
    this.palette = NotificationPalette.farmer,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final NotificationService _service = widget.service ?? NotificationService.instance;
  bool _isRefreshing = false;

  NotificationPalette get _palette => widget.palette;
  bool get _isBuyer => _service.role == NotificationService.roleBuyer;
  bool get _isMover => _service.role == NotificationService.roleMover;

  Future<void> _refresh() async {
    final Future<void> Function() handler = _service.refreshHandler ?? _service.syncServer;
    if (_isRefreshing) return;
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

  /// Kinds that open their own screen instead of the orders list: rating
  /// requests (capstone tickets 37, 39, 40) and the missing map pin (48).
  Future<bool> _openSpecial(NotificationModel alert) async {
    final kind = alert.kind ?? '';
    if (kind == 'rating.due' || kind == 'order.rate_requested') {
      await _service.markAsRead(alert.id);
      if (!mounted) return true;
      final orderId = int.tryParse(alert.orderId ?? '');
      if (orderId != null) {
        await openRateOrder(context, orderId);
      } else {
        await RatingsDue.check(force: true);
      }
      return true;
    }
    if (kind == 'rating.comment_not_shown' || kind == 'rating.reviewed') {
      await _service.markAsRead(alert.id);
      if (!mounted) return true;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const MyRatingsScreen()));
      return true;
    }
    if ((alert.opensStrikes && (_isBuyer || _isMover)) || (alert.opensCropRequests && !_isBuyer && !_isMover)) {
      await _service.markAsRead(alert.id);
      if (!mounted) return true;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => alert.opensCropRequests
              ? const CropProposalsScreen()
              : (_isBuyer ? const BuyerStrikesScreen() : const LogisticsStrikesScreen()),
        ),
      );
      return true;
    }
    if (kind == 'map_pin.missing') {
      // The "Add your map pin" banner is on Home.
      await _service.markAsRead(alert.id);
      await MapPinsService.refresh();
      if (mounted && ModalRoute.isCurrentOf(context) == true) Navigator.pop(context);
      return true;
    }
    return false;
  }

  Future<void> _open(NotificationModel alert) async {
    if (_leaving) return;
    if (await _openSpecial(alert)) return;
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
      backgroundColor: AppColors.page,
      appBar: pageAppBar(
          title: 'Notifications',
          actions: [
          AnimatedBuilder(
            animation: _service,
            builder: (context, _) {
              if (_service.unreadCount == 0) return const SizedBox.shrink();
              return TextButton(
                onPressed: _service.markAllAsRead,
                child: TrText(
                  'Mark all read',
                  style: TextStyle(color: _palette.dark, fontWeight: FontWeight.bold, fontSize: 12),
                ),
              );
            },
          ),
          AnimatedBuilder(
            animation: _service,
            builder: (context, _) {
              if (_service.notifications.isEmpty) return const SizedBox.shrink();
              return IconButton(
                tooltip: context.tr('Delete all'),
                icon: Icon(Icons.delete_sweep_outlined, color: _palette.dark),
                onPressed: _confirmDeleteAll,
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
          const canRefresh = true;

          final list = ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            children: [
              if (errors.isNotEmpty) _buildErrorBanner(errors, canRefresh),
              if (items.isEmpty)
                _buildEmptyState()
              else
                for (final item in items) ...[
                  // Swipe either way to delete it from this phone.
                  Dismissible(
                    key: ValueKey('notification-${item.id}'),
                    background: _deleteBackground(Alignment.centerLeft),
                    secondaryBackground: _deleteBackground(Alignment.centerRight),
                    onDismissed: (_) {
                      _service.delete([item.id]);
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(SnackBar(content: TrText('Notification deleted')));
                    },
                    child: _buildNotificationCard(item),
                  ),
                  const SizedBox(height: 8),
                ],
            ],
          );

          return RefreshIndicator(color: _palette.dark, onRefresh: _refresh, child: list);
        },
      ),
    );
  }

  Widget _deleteBackground(Alignment alignment) => Container(
        alignment: alignment,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(color: Colors.red.shade600, borderRadius: BorderRadius.circular(14)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.delete_outline, color: Colors.white),
            const SizedBox(width: 6),
            TrText('Delete', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ],
        ),
      );

  Future<void> _confirmDeleteAll() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const TrText('Delete all notifications?'),
        content: const TrText('They will be removed from this phone. New notifications still come in.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: TrText('Delete all', style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (sure == true) await _service.deleteAll();
  }

  Widget _buildErrorBanner(List<String> errors, bool canRefresh) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: AppColors.pale(Colors.amber.shade50), borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 16, color: AppColors.ink(Colors.amber.shade900)),
          const SizedBox(width: 8),
          Expanded(
            child: TrText(
              'Some alerts may be missing. {details}',
              values: {'details': errors.toSet().join(' ')},
              style: TextStyle(fontSize: 11, color: AppColors.ink(Colors.amber.shade900)),
            ),
          ),
          if (canRefresh)
            TextButton(
              onPressed: _isRefreshing ? null : _refresh,
              child: TrText(_isRefreshing ? 'Loading…' : 'Retry'),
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
            decoration: BoxDecoration(
              // A cream circle wouldn't show on the cream buyer background.
              color: _palette.light == _palette.background ? AppColors.surface : AppColors.pale(_palette.light),
              shape: BoxShape.circle,
            ),
            child: Icon(
              checked ? Icons.done_all_rounded : Icons.notifications_none_rounded,
              size: 48,
              color: _palette.dark,
            ),
          ),
          const SizedBox(height: 16),
          TrText(
            checked ? 'You\'re all caught up' : 'No alerts yet',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: TrText(
              _emptyHint(checked),
              style: const TextStyle(fontSize: 12, color: Colors.grey),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  String _emptyHint(bool checked) {
    if (_isMover) {
      return checked
          ? 'Chosen, withdrawn and completed deliveries, payouts and messages will show up here.'
          : 'Notifications appear once they have loaded.';
    }
    if (_isBuyer) {
      return checked
          ? 'Order confirmations, delivery trips, deliveries and cancellations will show up here.'
              ' Crops you asked to be notified about show up here when they are ready.'
          : 'Updates appear once your orders have loaded.';
    }
    return checked
        ? 'New orders, sold-out or low-stock listings and harvests in the next '
            '${NotificationService.harvestAlertDays} days will show up here.'
        : 'Alerts appear once your listings and orders have loaded on the Home screen.';
  }

  ({IconData icon, Color color}) _styleFor(NotificationModel n) {
    // Inbox items from the server: in the colour of whoever caused them
    // (green farmer, orange buyer, blue logistics), else by their kind.
    final sender = n.senderRole;
    if (sender != null) {
      final style = ChatRoleStyle.ofRole(sender);
      return (icon: style.icon, color: style.color);
    }
    final kind = n.kind;
    if (kind != null && kind.isNotEmpty) {
      if (n.opensStrikes) {
        return (
          icon: Icons.flag_rounded,
          color: kind == 'strike.recorded' ? Colors.red.shade600 : Colors.amber.shade800,
        );
      }
      if (kind == 'crop_type.matched') return (icon: Icons.eco_rounded, color: const Color(0xFF2E7D32));
      if (kind == 'load.ready') return (icon: Icons.local_shipping_rounded, color: Colors.blue.shade700);
      if (kind.endsWith('cancelled') || kind.endsWith('declined') || kind.endsWith('withdrawn') ||
          kind.endsWith('lapsed') || kind.endsWith('unpaid') || kind.endsWith('rejected') || kind == 'order.payment_overdue') {
        return (icon: Icons.cancel_rounded, color: Colors.red.shade600);
      }
      if (kind == 'order.completed' || kind == 'payout.sent' || kind.endsWith('approved') || kind == 'account.verified') {
        return (icon: Icons.check_circle_rounded, color: const Color(0xFF2E7D32));
      }
      if (kind.startsWith('order.payment') || kind.startsWith('payout')) {
        return (icon: Icons.payments_rounded, color: Colors.orange.shade800);
      }
      if (kind.startsWith('delivery.') || kind.startsWith('trip.') || kind == 'order.picked_up') {
        return (icon: Icons.local_shipping_rounded, color: Colors.blue.shade700);
      }
      if (kind == 'order.problem' || kind == 'order.problem_settled' || kind == 'preorder.short') {
        return (icon: Icons.report_problem_rounded, color: Colors.amber.shade800);
      }
      if (kind == 'message.received') return (icon: Icons.chat_bubble_rounded, color: _palette.dark);
      if (kind.startsWith('order.')) return (icon: Icons.shopping_bag_rounded, color: Colors.orange.shade800);
    }
    // Order updates: the id ends with the status they report.
    if (n.type == AlertType.order) {
      if (n.id.endsWith(':cancelled')) return (icon: Icons.cancel_rounded, color: Colors.red.shade600);
      if (n.id.endsWith(':delivered')) return (icon: Icons.check_circle_rounded, color: const Color(0xFF2E7D32));
      if (n.id.endsWith(':trip_assigned') || n.id.contains(':delivery_')) {
        return (icon: Icons.local_shipping_rounded, color: Colors.blue.shade700);
      }
    }
    switch (n.type) {
      case AlertType.order:
        return (icon: Icons.shopping_bag_rounded, color: Colors.orange.shade800);
      case AlertType.soldOut:
        return (icon: Icons.remove_shopping_cart_rounded, color: Colors.red.shade600);
      case AlertType.lowStock:
        return (icon: Icons.inventory_2_rounded, color: Colors.amber.shade800);
      case AlertType.harvest:
        return (icon: Icons.agriculture_rounded, color: _palette.dark);
      default:
        return (icon: Icons.notifications_active_rounded, color: _palette.accent);
    }
  }

  Widget _buildNotificationCard(NotificationModel notification) {
    final bool isUnread = !notification.isRead;
    final style = _styleFor(notification);
    final time = _formatTimestamp(notification.createdAt);
    final ownPage = notification.opensStrikes || notification.opensCropRequests;
    final canOpen = ownPage || (widget.canOpenAlerts && (notification.opensOrders || notification.opensListing));

    return Material(
      color: isUnread ? AppColors.surface : AppColors.surface.withValues(alpha: 0.7),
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
                // Read items keep a soft tint of the colour, so who it came
                // from still shows.
                decoration: BoxDecoration(
                  color: isUnread ? style.color : style.color.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(style.icon, color: isUnread ? Colors.white : style.color, size: 20),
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
                          child: TrText(
                            notification.title,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: isUnread ? FontWeight.bold : FontWeight.w600,
                              color: isUnread ? AppColors.text : AppColors.ink(Colors.grey.shade800),
                            ),
                          ),
                        ),
                        if (time != null) ...[
                          const SizedBox(width: 8),
                          TrText(
                            time,
                            style: TextStyle(
                              fontSize: 12,
                              color: isUnread ? _palette.dark : Colors.grey,
                              fontWeight: isUnread ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    TrText(
                      notification.message,
                      style: TextStyle(
                        fontSize: 12,
                        color: isUnread ? AppColors.text : AppColors.ink(Colors.grey.shade700),
                        height: 1.3,
                      ),
                    ),
                    if (canOpen) ...[
                      const SizedBox(height: 6),
                      TrText(
                        notification.opensStrikes
                            ? 'View Strikes ›'
                            : notification.opensCropRequests
                            ? 'View crop requests ›'
                            : notification.opensOrders
                            ? (notification.orderId != null ? 'View order ›' : 'View orders ›')
                            : 'Open listing ›',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _palette.dark),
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
