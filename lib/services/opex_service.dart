import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import '../models/farmer_listing_model.dart';
import '../models/opex_item.dart';
import 'farmer_service.dart';
import 'listing_management_service.dart';

/// Loads and caches the farmer's real per-listing expenses for the Expenses
/// screen: the listings from /api/farmers/listings/, then for every listing
/// its expenses, pricing and crop calendar.
///
/// There is no farm-wide expenses endpoint on the backend; expenses always
/// belong to one crop listing. Nothing is stored locally or invented: on a
/// failed call the server's message is kept so the screen can show it.
class OpexService extends ChangeNotifier {
  static final OpexService instance = OpexService._internal();
  factory OpexService() => instance;
  OpexService._internal();

  /// How many listings are requested from the server.
  static const int listingsLimit = 100;

  /// Most HTTP requests in flight at once while loading listing details.
  static const int maxConcurrentRequests = 30;

  final ListingManagementService _api = ListingManagementService.instance;
  final _RequestPool _pool = _RequestPool(maxConcurrentRequests);

  List<OpexListingEntry> _entries = [];
  bool _isLoadingListings = false;
  bool _hasLoaded = false;
  String? _listingsError;
  bool _mayHaveMoreListings = false;

  /// Bumped on logout so answers for the previous account are dropped.
  int _session = 0;

  /// Bumped per listings request so only the newest answer is used.
  int _listingsRequest = 0;

  /// Bumped whenever a new set of listings starts loading its details (and
  /// on logout) so late detail answers are dropped.
  int _generation = 0;

  List<OpexListingEntry> get entries => List.unmodifiable(_entries);
  bool get isLoadingListings => _isLoadingListings;

  /// True once the listings were loaded successfully at least once.
  bool get hasLoaded => _hasLoaded;

  /// Why the last listings request failed, or null.
  String? get listingsError => _listingsError;

  /// True when the server may hold more listings than were loaded.
  bool get mayHaveMoreListings => _mayHaveMoreListings;

  OpexListingEntry? entryFor(String listingId) {
    for (final e in _entries) {
      if (e.listingId == listingId) return e;
    }
    return null;
  }

  /// Clears every cached listing and expense (call on logout).
  void resetSession() {
    _session++;
    _listingsRequest++;
    _generation++;
    _entries = [];
    _isLoadingListings = false;
    _hasLoaded = false;
    _listingsError = null;
    _mayHaveMoreListings = false;
    notifyListeners();
  }

  /// Reloads the listings, then starts loading every listing's expenses,
  /// pricing and calendar in the background (each card shows its own
  /// progress). Completes once the listings themselves are in.
  Future<void> refresh() async {
    final session = _session;
    final request = ++_listingsRequest;
    _isLoadingListings = true;
    _listingsError = null;
    notifyListeners();

    final farmerService = FarmerService();
    final page = await farmerService.fetchFarmerListings(limit: listingsLimit);
    if (session != _session || request != _listingsRequest) return;

    final error = farmerService.lastListingsError;
    if (error != null) {
      // Keep what was shown before (it is real server data) and report the
      // failure; the screen shows a full error state if there is nothing.
      _listingsError = error;
      _isLoadingListings = false;
      notifyListeners();
      return;
    }

    final gen = ++_generation;
    final previous = {for (final e in _entries) e.listingId: e};
    final next = <OpexListingEntry>[];
    final seen = <String>{};
    for (final listing in page.results) {
      // A repeated id would be counted twice and break the crop picker.
      if (listing.listingId.isEmpty || !seen.add(listing.listingId)) continue;
      final entry = previous[listing.listingId] ?? OpexListingEntry(listing);
      entry
        ..listing = listing
        // Requests of the previous generation are ignored and never finish
        // their bookkeeping, so the counter starts over.
        ..pending = 0;
      next.add(entry);
    }

    _entries = next;
    // A paginated answer says so with `next`; a plain list (what the server
    // sends today) can only be cut off when it holds exactly the limit. More
    // rows than the limit means the server ignored it and sent everything.
    _mayHaveMoreListings = page.next != null || page.count == listingsLimit;
    _hasLoaded = true;
    _isLoadingListings = false;
    notifyListeners();

    for (final entry in next) {
      unawaited(_loadEntry(entry, gen, listJustLoaded: true));
    }
  }

  /// Loads the listings and their expenses only when nothing is loaded or
  /// loading yet, so screens that just read the cache (e.g. the monthly
  /// sales report) don't send the same requests again.
  Future<void> ensureLoaded() async {
    if (_hasLoaded || _isLoadingListings) return;
    await refresh();
  }

  /// Takes fresh copies of the farmer's listings (Home reloads them after
  /// every change and each minute), so names, prices, stock and visibility on
  /// the Crops tab and the Expenses screen match Home without a reload. A
  /// listing not in the cache yet (just published) reloads everything, and so
  /// does a removed one, which is only known when the list is [complete].
  void syncListings(List<FarmerListingModel> listings, {bool complete = false}) {
    if (!_hasLoaded || _isLoadingListings) return;
    if (complete) {
      final ids = {for (final l in listings) l.listingId};
      if (_entries.any((e) => !ids.contains(e.listingId))) {
        unawaited(refresh());
        return;
      }
    }
    var changed = false;
    for (final listing in listings) {
      final entry = entryFor(listing.listingId);
      if (entry == null) {
        // With more listings than the cache holds, it may just be past the limit.
        if (!_mayHaveMoreListings) {
          unawaited(refresh());
          return;
        }
        continue;
      }
      if (!_sameListing(entry.listing, listing)) {
        entry.listing = listing;
        changed = true;
      }
      final calendar = listing.calendar;
      if (calendar != null && !calendar.sameAs(entry.calendar)) {
        _setCalendar(entry, calendar);
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  /// True when nothing these screens show differs.
  static bool _sameListing(FarmerListingModel a, FarmerListingModel b) =>
      a.title == b.title &&
      a.cropName == b.cropName &&
      a.batchNumber == b.batchNumber &&
      a.pricePerKg == b.pricePerKg &&
      a.availableStockKg == b.availableStockKg &&
      a.isActive == b.isActive &&
      a.farmId == b.farmId &&
      a.farmerDelivers == b.farmerDelivers &&
      a.imageUrl == b.imageUrl;

  /// Retries every listing whose expenses couldn't be loaded.
  Future<void> retryFailedExpenses() async {
    await Future.wait([
      for (final e in _entries)
        if (e.expenses == null && !e.isLoading) retryListing(e.listingId),
    ]);
  }

  /// Reloads one listing's expenses, pricing and calendar (inline retry).
  Future<void> retryListing(String listingId) async {
    final entry = entryFor(listingId);
    if (entry == null) return;
    await _loadEntry(entry, _generation);
  }

  /// Refetches one listing's expenses and pricing, e.g. after a change.
  Future<void> refreshListingTotals(String listingId) async {
    final entry = entryFor(listingId);
    if (entry == null) return;
    final gen = _generation;
    await Future.wait([_fetchExpenses(entry, gen), _fetchPricing(entry, gen)]);
  }

  // --- Writes -------------------------------------------------------------

  Future<ListingOpResult<ListingExpense>> addExpense(
    String listingId, {
    required String tag,
    required double amount,
    DateTime? date,
  }) async {
    // The ids already saved, so a request that timed out can be checked
    // against a fresh list instead of being sent twice.
    final idsBefore = entryFor(listingId)?.expenses?.map((e) => e.id).toSet();
    final result = await _api.addExpense(listingId, tag: tag, amount: amount, date: date, idsBefore: idsBefore);
    if (result.success) {
      final entry = entryFor(listingId);
      final added = result.data;
      if (entry != null && added != null && entry.expenses != null && !entry.expenses!.any((e) => e.id == added.id)) {
        entry.expenses = [...entry.expenses!, added];
        notifyListeners();
      }
      unawaited(refreshListingTotals(listingId));
    }
    return result;
  }

  Future<ListingOpResult<ListingExpense>> updateExpense(
    String listingId,
    int expenseId, {
    String? tag,
    double? amount,
    DateTime? date,
  }) async {
    final result = await _api.updateExpense(listingId, expenseId, tag: tag, amount: amount, date: date);
    if (result.success) {
      final entry = entryFor(listingId);
      final updated = result.data;
      if (entry != null && updated != null && entry.expenses != null) {
        entry.expenses = [for (final e in entry.expenses!) e.id == expenseId ? updated : e];
        notifyListeners();
      }
      unawaited(refreshListingTotals(listingId));
    }
    return result;
  }

  Future<ListingOpResult<void>> deleteExpense(String listingId, int expenseId) async {
    final result = await _api.deleteExpense(listingId, expenseId);
    if (result.success) {
      final entry = entryFor(listingId);
      if (entry != null && entry.expenses != null) {
        entry.expenses = entry.expenses!.where((e) => e.id != expenseId).toList();
        notifyListeners();
      }
      unawaited(refreshListingTotals(listingId));
    }
    return result;
  }

  // --- Loading helpers ----------------------------------------------------

  /// [listJustLoaded]: the calendar that came with the listing list is new,
  /// so it isn't asked for again.
  Future<void> _loadEntry(OpexListingEntry entry, int gen, {bool listJustLoaded = false}) async {
    final listCalendar = listJustLoaded ? entry.listing.calendar : null;
    if (listCalendar != null) _setCalendar(entry, listCalendar);
    await Future.wait([
      _fetchExpenses(entry, gen),
      _fetchPricing(entry, gen),
      if (listCalendar == null) _fetchCalendar(entry, gen),
    ]);
    if (gen != _generation) return;
    if (!entry.initialLoadDone) {
      entry.initialLoadDone = true;
      notifyListeners();
    }
  }

  /// Uses [calendar] and drops the answer of any older calendar request.
  static void _setCalendar(OpexListingEntry entry, ListingCalendar calendar) {
    entry.calendarToken++;
    entry.calendar = calendar;
    entry.calendarError = null;
  }

  Future<void> _fetchExpenses(OpexListingEntry entry, int gen) async {
    final token = ++entry.expensesToken;
    final result = await _tracked(entry, gen, () => _api.fetchExpenses(entry.listingId));
    if (result == null) return;
    if (token != entry.expensesToken) {
      // A newer request owns the data, but this one may have been the last in
      // flight: tell the card it is no longer loading.
      notifyListeners();
      return;
    }
    if (result.success) {
      entry.expenses = result.data ?? const [];
      entry.expensesError = null;
    } else {
      entry.expensesError = result.message;
    }
    notifyListeners();
  }

  Future<void> _fetchPricing(OpexListingEntry entry, int gen) async {
    final token = ++entry.pricingToken;
    final result = await _tracked(entry, gen, () => _api.fetchPricing(entry.listingId));
    if (result == null) return;
    if (token != entry.pricingToken) {
      notifyListeners();
      return;
    }
    if (result.success) {
      entry.pricing = result.data;
      entry.pricingError = null;
    } else {
      entry.pricingError = result.message;
    }
    notifyListeners();
  }

  Future<void> _fetchCalendar(OpexListingEntry entry, int gen) async {
    final token = ++entry.calendarToken;
    final result = await _tracked(entry, gen, () => _api.fetchCalendar(entry.listingId));
    if (result == null) return;
    if (token != entry.calendarToken) {
      notifyListeners();
      return;
    }
    if (result.success) {
      entry.calendar = result.data;
      entry.calendarError = null;
    } else {
      entry.calendarError = result.message;
    }
    notifyListeners();
  }

  /// Runs [call] through the request pool and keeps [entry.pending] up to
  /// date. Returns null when the session or reload generation changed.
  Future<ListingOpResult<T>?> _tracked<T>(
    OpexListingEntry entry,
    int gen,
    Future<ListingOpResult<T>> Function() call,
  ) async {
    if (gen != _generation) return null;
    entry.pending++;
    notifyListeners();
    final result = await _pool.run<ListingOpResult<T>?>(() async => gen == _generation ? await call() : null);
    if (gen != _generation) return null;
    entry.pending = entry.pending > 0 ? entry.pending - 1 : 0;
    return result;
  }
}

/// Limits how many requests run at the same time.
class _RequestPool {
  _RequestPool(this.limit);

  final int limit;
  int _active = 0;
  final Queue<Completer<void>> _waiting = Queue();

  Future<T> run<T>(Future<T> Function() task) async {
    if (_active >= limit) {
      final turn = Completer<void>();
      _waiting.add(turn);
      // The finishing task hands its slot over, so _active stays the same.
      await turn.future;
    } else {
      _active++;
    }
    try {
      return await task();
    } finally {
      if (_waiting.isNotEmpty) {
        _waiting.removeFirst().complete();
      } else {
        _active--;
      }
    }
  }
}
