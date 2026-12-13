import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/crop_service.dart';
import '../../utils/crop_icons.dart';
import '../../utils/crop_status.dart';
import 'buyer_session.dart';

/// Shared number/date formats for the buyer screens.
class BuyerFormat {
  BuyerFormat._();

  static final NumberFormat _peso = NumberFormat.currency(locale: 'en_US', symbol: '₱', decimalDigits: 2);
  static final NumberFormat _kg = NumberFormat('#,##0.##', 'en_US');
  static final DateFormat _date = DateFormat('MMM d, yyyy');

  /// ₱1,234.50
  static String peso(double value) => _peso.format(value);

  /// 1,250.5 kg
  static String kg(double value) => '${_kg.format(value)} kg';

  /// 1,250.5 (no unit), for text fields.
  static String kgNumber(double value) => _kg.format(value).replaceAll(',', '');

  /// Dec 14, 2026
  static String date(DateTime value) => _date.format(value);

  static String pricePerKg(double price) => '${peso(price)}/kg';
}

/// Pill for a listing that can't be ordered ("Sold out", "Stock not set").
class UnavailableBadge extends StatelessWidget {
  final String label;
  const UnavailableBadge({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label.toUpperCase(),
        style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold, letterSpacing: 0.4),
      ),
    );
  }
}

/// Farmer-uploaded crop photo, or the crop's icon when there is none.
class CropPhoto extends StatelessWidget {
  final CropData crop;
  final double iconSize;
  const CropPhoto({super.key, required this.crop, this.iconSize = 40});

  @override
  Widget build(BuildContext context) {
    final fallback = _IconFallback(crop: crop, size: iconSize);
    final url = crop.photoUrl;
    if (url == null) return fallback;

    return Image.network(
      url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : Container(color: Colors.grey[100]),
      errorBuilder: (context, error, stackTrace) => fallback,
    );
  }
}

class _IconFallback extends StatelessWidget {
  final CropData crop;
  final double size;
  const _IconFallback({required this.crop, required this.size});

  @override
  Widget build(BuildContext context) {
    final icon = CropIcons.cropIconFor(crop.name);
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: icon.color.withValues(alpha: 0.10),
      alignment: Alignment.center,
      child: Text(icon.emoji, style: TextStyle(fontSize: size)),
    );
  }
}

/// Coloured pill showing Upcoming / Growing / Ready for Harvest.
class CropStatusBadge extends StatelessWidget {
  final CropStatus status;
  final bool solid;
  const CropStatusBadge({super.key, required this.status, this.solid = false});

  @override
  Widget build(BuildContext context) {
    final fg = solid ? Colors.white : status.color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: solid ? status.color : status.background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(status.icon, size: 12, color: fg),
          const SizedBox(width: 4),
          Text(
            status.label,
            style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}

/// Full-height message that still works inside a RefreshIndicator.
class MarketplaceMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const MarketplaceMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 72, color: Colors.grey[350]),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey[600], height: 1.4),
                  ),
                  if (action != null) ...[const SizedBox(height: 20), action!],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class MarketplaceLoading extends StatelessWidget {
  final String label;
  const MarketplaceLoading({super.key, this.label = 'Loading farmer listings...'});

  @override
  Widget build(BuildContext context) {
    // Scrollable so it can sit inside a RefreshIndicator.
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(color: Colors.orange),
                  const SizedBox(height: 16),
                  Text(label, style: TextStyle(color: Colors.grey[600])),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Error state with Retry. When the session is gone it offers "Log in again",
/// which logs out cleanly (clearing the cart and orders) via [BuyerSession].
class MarketplaceError extends StatelessWidget {
  final Object? error;
  final VoidCallback onRetry;

  /// Heading for the non-login error, e.g. "Couldn't load your orders".
  final String title;

  const MarketplaceError({
    super.key,
    required this.error,
    required this.onRetry,
    this.title = "Couldn't load listings",
  });

  @override
  Widget build(BuildContext context) {
    final needsLogin = error is MarketplaceException && (error as MarketplaceException).needsLogin;
    final message = error is MarketplaceException
        ? (error as MarketplaceException).message
        : 'Something went wrong while loading. Check your connection and try again.';

    return MarketplaceMessage(
      icon: needsLogin ? Icons.lock_outline : Icons.cloud_off,
      title: needsLogin ? 'Please log in again' : title,
      message: message,
      action: needsLogin
          ? ElevatedButton(
              onPressed: () => BuyerSession.logout(context, openLogin: true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.white),
              child: const Text('LOG IN AGAIN'),
            )
          : OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.orange),
            ),
    );
  }
}
