import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/notification_model.dart';
import '../../providers/cart_provider.dart';
import '../../services/crop_service.dart';
import '../../utils/crop_status.dart';
import 'listing_names.dart';

/// Crops a bulk buyer watches by name (e.g. "Peanut", "Tomato", "Rice").
/// Whenever the marketplace loads, any new On sale or Pre-order listing whose
/// crop matches becomes a buyer alert (the bell), once per listing.
///
/// This complements "Notify me when ready" on a single Pre-order listing
/// (HarvestAlerts). The backend has no watchlist, so it is kept on the phone
/// per buyer account and checked while the app is open.
class CropWatchlist extends ChangeNotifier {
  CropWatchlist._();

  static final CropWatchlist instance = CropWatchlist._();

  static String storageKey(String accountId) => 'buyer_crop_watchlist_v1_$accountId';

  final List<String> _names = [];
  final Set<String> _alerted = {};
  String? _accountId;

  List<String> get names => List.unmodifiable(_names);

  Future<void> attach(String? accountId) async {
    final id = accountId?.trim();
    if (id == null || id.isEmpty || id == _accountId) return;
    _accountId = id;
    _names.clear();
    _alerted.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey(id));
      if (raw != null && _accountId == id) {
        final data = jsonDecode(raw);
        if (data is Map) {
          _names.addAll([for (final n in (data['names'] as List? ?? const [])) n.toString()]);
          _alerted.addAll([for (final n in (data['alerted'] as List? ?? const [])) n.toString()]);
        }
      }
    } catch (e) {
      debugPrint('Couldn\'t read the crop watchlist: $e');
    }
    notifyListeners();
  }

  Future<void> _persist() async {
    final account = _accountId;
    if (account == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      // Keep the alerted list bounded.
      final alerted = _alerted.toList();
      final trimmed = alerted.length > 500 ? alerted.sublist(alerted.length - 500) : alerted;
      await prefs.setString(storageKey(account), jsonEncode({'names': _names, 'alerted': trimmed}));
    } catch (e) {
      debugPrint('Couldn\'t store the crop watchlist: $e');
    }
  }

  Future<void> add(String name) async {
    final clean = name.trim();
    if (clean.isEmpty || _names.any((n) => n.toLowerCase() == clean.toLowerCase())) return;
    _names.add(clean);
    notifyListeners();
    await _persist();
  }

  Future<void> remove(String name) async {
    _names.removeWhere((n) => n.toLowerCase() == name.toLowerCase());
    notifyListeners();
    await _persist();
  }

  /// New alerts for listings in [listings] that match a watched crop and
  /// have not alerted before. Sold-out listings are skipped.
  Future<List<NotificationModel>> check(List<CropData> listings, {DateTime? now}) async {
    if (_names.isEmpty) return const [];
    final alerts = <NotificationModel>[];
    for (final crop in listings) {
      final id = crop.listingId;
      if (id == null || const {'Sold out', 'Fully reserved'}.contains(CartProvider.unavailableLabel(crop))) continue;
      final text = '${crop.buyerDisplayName} ${crop.name}'.toLowerCase();
      final watched = _names.where((n) => text.contains(n.toLowerCase())).firstOrNull;
      if (watched == null) continue;
      final key = 'watch:$id';
      if (_alerted.contains(key)) continue;
      _alerted.add(key);
      final onSale = SaleStatusResolver.of(crop, now: now) == SaleStatus.onSale;
      final farmer = crop.farmerName ?? crop.farmName ?? 'a farmer';
      alerts.add(NotificationModel(
        id: key,
        type: AlertType.harvest,
        title: onSale ? 'On sale now: ${crop.buyerDisplayName}' : 'New pre-order: ${crop.buyerDisplayName}',
        message: '${crop.buyerDisplayName} from $farmer matches your watched crop "$watched". '
            '${onSale ? 'Order now.' : SaleStatusResolver.labelWithDate(crop, now: now)}',
        listingId: id,
        createdAt: now ?? DateTime.now(),
      ));
    }
    if (alerts.isNotEmpty) await _persist();
    return alerts;
  }

  void reset() {
    _accountId = null;
    _names.clear();
    _alerted.clear();
    notifyListeners();
  }
}
