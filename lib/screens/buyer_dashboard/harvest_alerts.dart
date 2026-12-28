import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/notification_model.dart';
import '../../providers/cart_provider.dart';
import '../../services/crop_service.dart';
import '../../utils/crop_status.dart';
import 'buy_again.dart' show listingDisplayName, reloadListingsWithProgress;
import 'buyer_order_notifications.dart' show buyerAccountId;
import 'crop_details_screen.dart';
import 'marketplace_widgets.dart';
import '../../localization/app_phrases.dart';

// "Notify me when ready": the buyer watches Pre-order crops (still growing)
// and gets an in-app alert once they are On sale (see SaleStatusResolver).
// The backend has no such feature, so the watch list is kept on the phone,
// per account.

/// A watched crop that is now On sale.
class HarvestReadyEvent {
  final String listingId;

  /// Short title, e.g. "On sale now: Onion (White)".
  final String title;

  /// e.g. "Onion (White) from Juan Dela Cruz is harvested and on sale. Order now."
  final String message;

  const HarvestReadyEvent({required this.listingId, required this.title, required this.message});

  /// The buyer notification for this event. Its id is `harvest:<listingId>`;
  /// tapping it opens the listing (see [openBuyerListing]).
  NotificationModel toNotification({DateTime? now}) => NotificationModel(
        id: '${AlertType.harvest}:$listingId',
        type: AlertType.harvest,
        title: title,
        message: message,
        listingId: listingId,
        createdAt: now ?? DateTime.now(),
      );
}

/// One watched listing as stored on the phone.
class _Watch {
  final String title;
  final String? farmer;

  /// [CropStatus.name] when the buyer started watching (kept in this format
  /// so lists stored by older versions still read the same).
  final String status;
  final DateTime watchedAt;

  /// Last time the listing was in the feed; dropped 60 days after this.
  DateTime lastSeen;

  _Watch({
    required this.title,
    required this.farmer,
    required this.status,
    required this.watchedAt,
    required this.lastSeen,
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        'farmer': farmer,
        'status': status,
        'watched_at': watchedAt.toUtc().toIso8601String(),
        'last_seen': lastSeen.toUtc().toIso8601String(),
      };

  /// Null when the stored entry is unreadable.
  static _Watch? fromJson(dynamic json) {
    if (json is! Map) return null;
    final title = json['title'];
    final watchedAt = DateTime.tryParse('${json['watched_at']}')?.toLocal();
    if (title is! String || watchedAt == null) return null;
    final farmer = json['farmer'];
    final status = json['status'];
    return _Watch(
      title: title,
      farmer: farmer is String ? farmer : null,
      status: status is String ? status : '',
      watchedAt: watchedAt,
      lastSeen: DateTime.tryParse('${json['last_seen']}')?.toLocal() ?? watchedAt,
    );
  }
}

/// The bulk buyer's watched crops ("Notify me when ready").
///
/// Call [attach] with the account id when the dashboard opens, [checkListings]
/// after every listings load, and [reset] on logout.
class HarvestAlerts extends ChangeNotifier {
  HarvestAlerts._();

  static final HarvestAlerts instance = HarvestAlerts._();

  /// A watched listing missing from the feed this long is dropped.
  static const int keepMissingDays = 60;

  final Map<String, _Watch> _watches = {};

  /// Listings whose watch is being switched on/off (double-tap guard).
  final Set<String> _busy = {};

  String? _accountId;
  bool _loaded = false;
  Future<void>? _loading;

  /// Bumped by [reset], so a load that started before it is ignored.
  int _session = 0;

  static String _key(String accountId) => 'buyer_harvest_alerts_v1_$accountId';

  /// Ids of the watched listings.
  Set<String> get watchedIds => Set.unmodifiable(_watches.keys);

  /// True once the account's watch list was read from the phone.
  bool get isLoaded => _loaded;

  /// Loads the watch list of [accountId]. With a null id nothing is stored
  /// on the phone (the list lives in memory only). Calls for the same
  /// account share one load.
  Future<void> attach(String? accountId) {
    if (_loaded && accountId == _accountId) return Future.value();
    final running = _loading;
    if (running != null && accountId == _accountId) return running;
    late final Future<void> load;
    load = _load(accountId).whenComplete(() {
      if (identical(_loading, load)) _loading = null;
    });
    _loading = load;
    return load;
  }

  Future<void> _load(String? accountId) async {
    final session = _session;
    _accountId = accountId;
    _loaded = false;
    _watches.clear();
    final found = <String, _Watch>{};
    if (accountId != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_key(accountId));
        final decoded = raw == null ? null : jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((id, value) {
            final watch = _Watch.fromJson(value);
            if (watch != null) found['$id'] = watch;
          });
        }
      } catch (e) {
        debugPrint('Couldn\'t read the harvest alerts: $e');
      }
    }
    // Logged out or switched account meanwhile: keep out of the new state.
    if (session != _session || accountId != _accountId) return;
    _watches
      ..clear()
      ..addAll(found);
    _loaded = true;
    notifyListeners();
  }

  /// Waits for the watch list (attaching the logged-in buyer if needed).
  Future<void> _ensureLoaded() {
    if (_loaded) return Future.value();
    return _loading ?? attach(buyerAccountId());
  }

  bool isWatching(String? listingId) => listingId != null && _watches.containsKey(listingId);

  /// Only Pre-order crops (still growing) with a listing id can be watched.
  static bool canWatch(CropData crop) =>
      crop.listingId != null && SaleStatusResolver.of(crop) == SaleStatus.preOrder;

  /// Starts or stops watching [crop]. Starting is ignored for crops that
  /// are On sale already (see [canWatch]).
  Future<void> toggle(CropData crop) async {
    final id = crop.listingId;
    if (id == null || !_busy.add(id)) return;
    final session = _session;
    try {
      await _ensureLoaded();
      // Logged out while loading: don't touch the next account's list.
      if (session != _session || !_loaded) return;
      if (_watches.containsKey(id)) {
        _watches.remove(id);
      } else {
        if (!canWatch(crop)) return;
        final now = DateTime.now();
        _watches[id] = _Watch(
          title: listingDisplayName(crop),
          farmer: crop.farmerName ?? crop.farmName,
          status: CropStatusResolver.of(crop).name,
          watchedAt: now,
          lastSeen: now,
        );
      }
      notifyListeners();
      await _save();
    } finally {
      _busy.remove(id);
    }
  }

  /// Looks for watched crops that are On sale now, in freshly loaded
  /// [listings]: either the farmer's growth stage says harvesting, packing
  /// or ready, or the expected harvest date has come. Each one is returned
  /// once and then stops being watched. Watched listings missing from the
  /// feed for [keepMissingDays] days are dropped.
  ///
  /// Returns nothing until the watch list is loaded; see
  /// [checkListingsWhenLoaded].
  List<HarvestReadyEvent> checkListings(List<CropData> listings, {DateTime? now}) {
    if (!_loaded || _watches.isEmpty) return const [];
    final today = now ?? DateTime.now();
    final byId = <String, CropData>{
      for (final crop in listings)
        if (crop.listingId != null) crop.listingId!: crop,
    };

    final events = <HarvestReadyEvent>[];
    var changed = false;
    for (final id in _watches.keys.toList()) {
      final watch = _watches[id]!;
      final crop = byId[id];

      if (crop == null) {
        // Gone from the feed: keep it a while, it may come back.
        if (today.difference(watch.lastSeen).inDays > keepMissingDays) {
          _watches.remove(id);
          changed = true;
        }
        continue;
      }

      if (SaleStatusResolver.of(crop, now: today) == SaleStatus.onSale) {
        // Older versions also let buyers watch crops with no dates or stage
        // ("Not scheduled"). Those count as On sale now although nothing
        // changed, so they are dropped without an alert.
        final nothingChanged = watch.status == CropStatus.unscheduled.name &&
            CropStatusResolver.of(crop, now: today) == CropStatus.unscheduled;
        if (!nothingChanged) events.add(_readyEvent(crop, watch));
        _watches.remove(id); // fires once
        changed = true;
      } else if (!DateUtils.isSameDay(watch.lastSeen, today)) {
        watch.lastSeen = today;
        changed = true;
      }
    }

    if (changed) {
      notifyListeners();
      unawaited(_save());
    }
    return events;
  }

  /// [checkListings] after the watch list has loaded (it may still be
  /// loading when the first listings arrive).
  Future<List<HarvestReadyEvent>> checkListingsWhenLoaded(List<CropData> listings) async {
    final loading = _loading;
    if (!_loaded && loading != null) await loading;
    return checkListings(listings);
  }

  HarvestReadyEvent _readyEvent(CropData crop, _Watch watch) {
    final name = listingDisplayName(crop);
    final farmer = crop.farmerName ?? crop.farmName ?? watch.farmer ?? (crop.farmerVerified ? 'a verified farmer' : 'a farmer');
    final unavailable = CartProvider.unavailableLabel(crop);
    final ending = unavailable == null
        ? 'Order now.'
        : 'It can\'t be ordered right now (${unavailable.toLowerCase()}).';
    return HarvestReadyEvent(
      listingId: crop.listingId!,
      title: 'On sale now: $name',
      message: '$name from $farmer is harvested and on sale. $ending',
    );
  }

  /// Stores the watch list of the current account. The data is taken now,
  /// so a later logout can't make it save an empty list over it.
  Future<void> _save() async {
    final accountId = _accountId;
    if (accountId == null) return; // unknown account: memory only
    final data = jsonEncode({for (final e in _watches.entries) e.key: e.value.toJson()});
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(accountId), data);
    } catch (e) {
      debugPrint('Couldn\'t store the harvest alerts: $e');
    }
  }

  /// Forgets the account's watch list in memory (call on logout). The copy
  /// on the phone stays under the account's id for its next login.
  void reset() {
    _session++;
    _loading = null;
    _loaded = false;
    _accountId = null;
    _watches.clear();
    _busy.clear();
    notifyListeners();
  }
}

/// Opens a listing by id (e.g. from a "ready for harvest" notification):
/// from the last loaded feed, or after loading it again. Says so when the
/// listing is gone.
Future<void> openBuyerListing(BuildContext context, String listingId) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final rootContext = navigator.context;
  final messenger = ScaffoldMessenger.of(rootContext);
  CropData? find(List<CropData> list) {
    for (final crop in list) {
      if (crop.listingId == listingId) return crop;
    }
    return null;
  }

  var crop = find(CropService.lastMarketplaceListings);
  if (crop == null) {
    final fresh = await reloadListingsWithProgress(
      rootContext,
      onRetry: () => openBuyerListing(rootContext, listingId),
    );
    if (fresh == null || !navigator.mounted) return;
    crop = find(fresh);
  }
  if (!navigator.mounted) return;
  if (crop == null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: TrText('This listing is no longer in the marketplace.')));
    return;
  }
  final listing = crop;
  navigator.push(MaterialPageRoute(builder: (_) => CropDetailsScreen(crop: listing)));
}

/// "Notify me when on sale" for a Pre-order crop. While watching it shows
/// "You'll be notified" (filled); tapping again turns it off. Hidden when
/// the crop is On sale or has no listing id.
class NotifyWhenReadyButton extends StatelessWidget {
  final CropData crop;

  const NotifyWhenReadyButton({super.key, required this.crop});

  Future<void> _toggle(BuildContext context) async {
    final alerts = HarvestAlerts.instance;
    final messenger = ScaffoldMessenger.of(context);
    final wasWatching = alerts.isWatching(crop.listingId);
    await alerts.toggle(crop);
    final watching = alerts.isWatching(crop.listingId);
    if (watching == wasWatching) return; // nothing changed (e.g. double tap)
    final name = listingDisplayName(crop);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: TrText(
            watching
                ? 'We\'ll let you know in Notifications when {name} is harvested and on sale.'
                : 'Harvest alert for {name} turned off.',
            values: {'name': name},
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    if (!HarvestAlerts.canWatch(crop)) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: HarvestAlerts.instance,
      builder: (context, _) {
        final watching = HarvestAlerts.instance.isWatching(crop.listingId);
        final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
        const padding = EdgeInsets.symmetric(horizontal: 16, vertical: 10);

        if (watching) {
          return Tooltip(
            message: 'Tap to stop the harvest alert',
            child: FilledButton.icon(
              onPressed: () => _toggle(context),
              icon: const Icon(Icons.notifications_active, size: 20),
              label: const TrText('You\'ll be notified', textAlign: TextAlign.center),
              style: FilledButton.styleFrom(
                backgroundColor: BuyerColors.orange,
                foregroundColor: BuyerColors.onOrange,
                minimumSize: const Size(0, 44),
                padding: padding,
                shape: shape,
              ),
            ),
          );
        }
        return OutlinedButton.icon(
          onPressed: () => _toggle(context),
          icon: const Icon(Icons.notifications_none, size: 20),
          label: const TrText('Notify me when on sale', textAlign: TextAlign.center),
          style: OutlinedButton.styleFrom(
            foregroundColor: BuyerColors.dark,
            side: const BorderSide(color: BuyerColors.orange),
            minimumSize: const Size(0, 44),
            padding: padding,
            shape: shape,
          ),
        );
      },
    );
  }
}
