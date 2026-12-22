import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../utils/stable_network_image.dart';
import 'package:intl/intl.dart';
import '../../services/crop_service.dart';
import '../../utils/crop_icons.dart';
import '../../utils/crop_status.dart';
import 'buyer_session.dart';
import '../../providers/cart_provider.dart';
import '../../localization/app_phrases.dart';

/// Brand colours of the buyer screens.
class BuyerColors {
  BuyerColors._();

  /// Accent orange (#F57C00): prices, links, buttons.
  static const Color orange = Color(0xFFF57C00);

  /// Darker orange for small text on cream, where #F57C00 is hard to read.
  static const Color dark = Color(0xFFE65100);

  /// Cream (#FFF5E6): highlighted cards and backgrounds.
  static const Color cream = Color(0xFFFFF5E6);

  /// Soft border for cream cards.
  static const Color creamBorder = Color(0xFFFFE0B2);

  /// Green of the verified badge: it is about the farmer.
  static const Color verified = Color(0xFF2E7D32);
}

/// Circular farmer photo with an initials avatar when there is none (or it
/// fails to load).
class FarmerAvatar extends StatelessWidget {
  final String? photoUrl;
  final String? name;
  final double size;
  final bool border;

  const FarmerAvatar({super.key, this.photoUrl, this.name, this.size = 48, this.border = false});

  static String initialsOf(String? name) {
    final words = (name ?? '').trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '';
    final first = words.first.characters.first;
    final last = words.length > 1 ? words.last.characters.first : '';
    return (first + last).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final initials = initialsOf(name);
    final fallback = Container(
      color: AppColors.pale(BuyerColors.cream),
      alignment: Alignment.center,
      child: initials.isEmpty
          ? Icon(Icons.person, size: size * 0.55, color: BuyerColors.orange)
          : TrText(
              initials,
              style: TextStyle(
                color: BuyerColors.orange,
                fontWeight: FontWeight.bold,
                fontSize: size * 0.36,
              ),
            ),
    );

    final url = photoUrl;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: border ? Border.all(color: Colors.white, width: 3) : Border.all(color: BuyerColors.creamBorder),
        boxShadow: border ? [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 8)] : null,
      ),
      child: ClipOval(
        child: (url == null || url.isEmpty)
            ? fallback
            : Image(
                image: StableNetworkImage(url),
                fit: BoxFit.cover,
                width: size,
                height: size,
                loadingBuilder: (context, child, progress) => progress == null ? child : fallback,
                errorBuilder: (context, error, stackTrace) => fallback,
              ),
      ),
    );
  }
}

/// "Verified farmer" pill. [compact] shows only the check icon.
class VerifiedBadge extends StatelessWidget {
  final bool compact;
  final String label;
  const VerifiedBadge({super.key, this.compact = false, this.label = 'Verified'});

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return const Tooltip(
        message: 'Verified by FTH',
        child: Icon(Icons.verified, size: 18, color: BuyerColors.verified),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: BuyerColors.verified.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.verified, size: 13, color: BuyerColors.verified),
          const SizedBox(width: 4),
          TrText(
            label,
            style: const TextStyle(color: BuyerColors.verified, fontSize: 12, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}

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

  /// "150 kg available", or "150 kg estimated" for a Preorder: what can be
  /// pre-ordered comes from the farmer's expected harvest (80% of it, less
  /// accepted Preorders), not from stock already harvested.
  static String stock(double value, {bool preorder = false}) =>
      '${kg(value)} ${preorder ? 'estimated' : 'available'}';

  /// "Only 150 kg available", or for a Preorder "Only 150 kg (estimated) can be pre-ordered".
  static String onlyStock(double value, {bool preorder = false}) =>
      preorder ? 'Only ${kg(value)} (estimated) can be pre-ordered' : 'Only ${kg(value)} available';

  /// 1,250.5 (no unit), for text fields.
  static String kgNumber(double value) => _kg.format(value).replaceAll(',', '');

  /// Dec 14, 2026
  static String date(DateTime value) => _date.format(value);

  /// Dec 14
  static String shortDate(DateTime value) => _short.format(value);
  static final DateFormat _short = DateFormat('MMM d');

  /// "today", "in 3 days", "2 weeks ago" — rough, for buyers.
  static String relativeDays(int days) {
    if (days == 0) return 'today';
    if (days == 1) return 'tomorrow';
    if (days == -1) return 'yesterday';
    final n = days.abs();
    final String span;
    if (n < 14) {
      span = '$n days';
    } else if (n < 60) {
      span = '${(n / 7).round()} weeks';
    } else {
      span = '${(n / 30).round()} months';
    }
    return days > 0 ? 'in $span' : '$span ago';
  }

  static String pricePerKg(double price) => '${peso(price)}/kg';
}

/// Listings loaded after the buyer feed they were loaded with (e.g. by the
/// farmer profile endpoint), mapped to that feed.
final Expando<List<CropData>> _newerThanFeed = Expando<List<CropData>>();

/// Marks [listings] as newer than the buyer feed loaded now, e.g. the
/// listings of a farmer's profile. [newestListingCopy] keeps them until the
/// feed is reloaded.
void markNewerThanFeed(Iterable<CropData> listings) {
  final feed = CropService.lastMarketplaceListings;
  for (final crop in listings) {
    _newerThanFeed[crop] = feed;
  }
}

/// The newest copy of [crop]. Some screens reload the buyer feed
/// ([CropService.lastMarketplaceListings]) without updating the screen a
/// listing was opened from, so that screen's copy can have an old price or
/// stock. Returns the feed's copy then, else [crop].
CropData newestListingCopy(CropData crop) {
  final id = crop.listingId;
  if (id == null) return crop;
  final feed = CropService.lastMarketplaceListings;
  if (identical(_newerThanFeed[crop], feed)) return crop;
  for (final other in feed) {
    if (other.listingId == id) return other;
  }
  return crop;
}

/// Reloads the buyer feed quietly after something changed the stock on the
/// server (an order placed or cancelled). The Browse and Farmers tabs, the
/// crop page, the farmer profile and the cart pick up the new listings
/// through [CropService.marketplaceFeedVersion]. A failure is only logged:
/// the screens keep what they show, and pull to refresh shows the error.
Future<void> reloadFeedAfterStockChange() async {
  try {
    await CropService.loadMarketplaceListings();
  } catch (e) {
    debugPrint('Reloading the listings after an order change failed: $e');
  }
}

/// One tag on a crop: "On sale", "Pre-order", "Fully reserved", "Best price".
/// All have the same size and shape; only the colours differ. Shrinks to fit
/// at large text.
class CropTag extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;
  final Color background;
  final Color? border;

  const CropTag({
    super.key,
    required this.icon,
    required this.text,
    this.color = Colors.white,
    required this.background,
    this.border,
  });

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: border ?? background),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: color),
              const SizedBox(width: 4),
              TrText(
                text,
                maxLines: 1,
                style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      );
}

/// Tag of a listing that can't be ordered ("Fully reserved", "Out of stock").
class UnavailableBadge extends StatelessWidget {
  final String label;
  const UnavailableBadge({super.key, required this.label});

  @override
  Widget build(BuildContext context) => CropTag(icon: Icons.block, text: label, background: const Color(0xFF616161));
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

    return Image(
      image: StableNetworkImage(url),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : Container(color: AppColors.pale(Colors.grey.shade100)),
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
    // The crop type ("Peanut") first, then the farmer's own listing title.
    final icon = CropIcons.cropIconForAny([crop.cropTypeName, crop.name]);
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: icon.color.withValues(alpha: 0.10),
      alignment: Alignment.center,
      child: TrText(icon.emoji, style: TextStyle(fontSize: size)),
    );
  }
}

/// "On sale" / "Pre-order" pill of a listing (rules in [SaleStatusResolver]).
/// On sale is solid orange; Pre-order is cream with an orange border and,
/// unless [compact], adds the expected harvest date when the farmer set one
/// ("Pre-order · Harvest Jan 10"). Shrinks to fit at large text.
class SaleStatusBadge extends StatelessWidget {
  final CropData crop;

  /// Short label only, for small tiles and rows.
  final bool compact;

  const SaleStatusBadge({super.key, required this.crop, this.compact = false});

  /// Text of the Pre-order pill: a darker orange that stays readable on cream.
  static const Color preOrderText = Color(0xFFB34700);

  /// Labels from [CartProvider.unavailableLabel] that mean "no stock to sell".
  static const Set<String> _noStockLabels = {'Sold out', 'Fully reserved', 'Stock not set', 'Unavailable'};

  /// True when the listing has no orderable stock, so "On sale" / "Pre-order"
  /// must not be shown; an Out of Stock / Unavailable badge replaces it.
  static bool hidesSaleStatus(CropData crop) => _noStockLabels.contains(CartProvider.unavailableLabel(crop));

  @override
  Widget build(BuildContext context) {
    final unavailable = CartProvider.unavailableLabel(crop);
    if (_noStockLabels.contains(unavailable)) {
      return UnavailableBadge(label: unavailable == 'Sold out' ? 'Out of stock' : unavailable!);
    }
    final status = SaleStatusResolver.of(crop);
    final onSale = status == SaleStatus.onSale;
    final text = compact ? SaleStatusResolver.label(status) : SaleStatusResolver.labelWithDate(crop);
    final fg = onSale ? Colors.white : preOrderText;

    return Tooltip(
      // Long-press explains the badge in a sentence.
      message: SaleStatusResolver.explanation(crop),
      child: CropTag(
        icon: onSale ? Icons.check_circle : Icons.schedule,
        text: text,
        color: fg,
        background: onSale ? BuyerColors.orange : AppColors.pale(BuyerColors.cream),
        border: BuyerColors.orange,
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
                  TrText(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.text),
                  ),
                  const SizedBox(height: 8),
                  TrText(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.ink(Colors.grey.shade600), height: 1.4),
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
                  const CircularProgressIndicator(color: BuyerColors.orange),
                  const SizedBox(height: 16),
                  TrText(label, style: TextStyle(color: AppColors.ink(Colors.grey.shade600))),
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
              style: ElevatedButton.styleFrom(backgroundColor: BuyerColors.orange, foregroundColor: Colors.white),
              child: const TrText('LOG IN AGAIN'),
            )
          : OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const TrText('Retry'),
              style: OutlinedButton.styleFrom(foregroundColor: BuyerColors.orange),
            ),
    );
  }
}
