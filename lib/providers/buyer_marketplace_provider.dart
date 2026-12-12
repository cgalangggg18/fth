import 'package:flutter/material.dart';
import '../models/buyer_marketplace_models.dart';
import '../services/buyer_api_client.dart';
import '../services/buyer_marketplace_service.dart';

enum ListingSortOption { priceAsc, priceDesc, stockDesc }

class BuyerMarketplaceProvider with ChangeNotifier {
  final BuyerMarketplaceService _service = BuyerMarketplaceService();

  // --- LISTINGS STATE ---
  List<BuyerListing> _listings = [];
  bool _isLoadingListings = false;
  bool _isMoreLoadingListings = false;
  String? _listingsError;
  int _listingsOffset = 0;
  int _totalListingsCount = 0;
  bool _hasMoreListings = true;

  String _searchQuery = '';
  String _selectedCategory = 'All';
  ListingSortOption _sortOption = ListingSortOption.priceAsc;

  // --- SELECTED LISTING & DELIVERIES STATE ---
  BuyerListing? _selectedListing;
  List<DeliveryCompany> _deliveryCompanies = [];
  bool _isLoadingCompanies = false;
  DeliveryCompany? _selectedDeliveryCompany;

  // --- RESERVATION PROCESSING STATE ---
  bool _isReservingOrder = false;

  // --- ORDERS STATE ---
  List<BuyerOrder> _orders = [];
  bool _isLoadingOrders = false;
  String? _ordersError;
  int _ordersOffset = 0;
  bool _hasMoreOrders = true;

  // GETTERS
  List<BuyerListing> get listings => _listings;
  bool get isLoadingListings => _isLoadingListings;
  bool get isMoreLoadingListings => _isMoreLoadingListings;
  String? get listingsError => _listingsError;
  bool get hasMoreListings => _hasMoreListings;
  int get totalListingsCount => _totalListingsCount;
  int get ordersOffset => _ordersOffset;
  bool get hasMoreOrders => _hasMoreOrders;

  String get searchQuery => _searchQuery;
  String get selectedCategory => _selectedCategory;
  ListingSortOption get sortOption => _sortOption;

  BuyerListing? get selectedListing => _selectedListing;
  List<DeliveryCompany> get deliveryCompanies => _deliveryCompanies;
  bool get isLoadingCompanies => _isLoadingCompanies;
  DeliveryCompany? get selectedDeliveryCompany => _selectedDeliveryCompany;

  bool get isReservingOrder => _isReservingOrder;

  List<BuyerOrder> get orders => _orders;
  bool get isLoadingOrders => _isLoadingOrders;
  String? get ordersError => _ordersError;

  /// Filtered & Sorted Listings computed property for Client-Side Search & Sort
  List<BuyerListing> get filteredListings {
    List<BuyerListing> result = _listings.where((item) {
      final nameMatches = item.cropName.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          item.title.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          item.farmName.toLowerCase().contains(_searchQuery.toLowerCase());

      final catMatches = _selectedCategory == 'All' ||
          item.cropName.toLowerCase().contains(_selectedCategory.split(' ')[0].toLowerCase());

      return nameMatches && catMatches;
    }).toList();

    switch (_sortOption) {
      case ListingSortOption.priceAsc:
        result.sort((a, b) => a.pricePerKg.compareTo(b.pricePerKg));
        break;
      case ListingSortOption.priceDesc:
        result.sort((a, b) => b.pricePerKg.compareTo(a.pricePerKg));
        break;
      case ListingSortOption.stockDesc:
        result.sort((a, b) => b.availableStockKg.compareTo(a.availableStockKg));
        break;
    }

    return result;
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setSelectedCategory(String category) {
    _selectedCategory = category;
    notifyListeners();
  }

  void setSortOption(ListingSortOption option) {
    _sortOption = option;
    notifyListeners();
  }

  void selectListing(BuyerListing listing) {
    _selectedListing = listing;
    notifyListeners();
  }

  void setSelectedDeliveryCompany(DeliveryCompany? company) {
    _selectedDeliveryCompany = company;
    notifyListeners();
  }

  /// Initial or Pull-to-Refresh Listings load
  Future<void> loadInitialListings() async {
    _isLoadingListings = true;
    _listingsError = null;
    _listingsOffset = 0;
    _listings = [];
    _hasMoreListings = true;
    notifyListeners();

    try {
      final result = await _service.fetchListings(limit: 20, offset: 0);
      _listings = result.results;
      _totalListingsCount = result.count;
      _listingsOffset = _listings.length;
      _hasMoreListings = result.next != null || _listings.length < result.count;
    } on RateLimitException catch (rle) {
      _listingsError = rle.message;
    } on AuthExpiredException catch (aee) {
      _listingsError = aee.message;
    } catch (e) {
      _listingsError = 'Unable to load produce listings. Please try again.';
    }

    _isLoadingListings = false;
    notifyListeners();
  }

  /// Infinite Scroll Pagination load
  Future<void> loadMoreListings() async {
    if (_isMoreLoadingListings || !_hasMoreListings || _isLoadingListings) return;

    _isMoreLoadingListings = true;
    notifyListeners();

    try {
      final result = await _service.fetchListings(limit: 20, offset: _listingsOffset);
      _listings.addAll(result.results);
      _listingsOffset = _listings.length;
      _hasMoreListings = result.next != null && _listings.length < result.count;
    } catch (e) {
      debugPrint('Error loading more listings: $e');
    }

    _isMoreLoadingListings = false;
    notifyListeners();
  }

  /// Loads optional delivery companies
  Future<void> loadDeliveryCompanies() async {
    if (_deliveryCompanies.isNotEmpty) return;

    _isLoadingCompanies = true;
    notifyListeners();

    try {
      _deliveryCompanies = await _service.fetchDeliveryCompanies();
      if (_deliveryCompanies.isNotEmpty && _selectedDeliveryCompany == null) {
        _selectedDeliveryCompany = _deliveryCompanies.first;
      }
    } catch (e) {
      debugPrint('Error loading delivery companies: $e');
    }

    _isLoadingCompanies = false;
    notifyListeners();
  }

  /// Reserve Order execution
  Future<OrderReservationResult> reserveOrder({
    required String listingId,
    required double quantityKg,
    String? deliveryDate,
    int? deliveryCompanyId,
    required String idempotencyKey,
    bool confirmRepeat = false,
  }) async {
    _isReservingOrder = true;
    notifyListeners();

    OrderReservationResult result;
    try {
      result = await _service.reserveOrder(
        listingId: listingId,
        quantityKg: quantityKg,
        deliveryDate: deliveryDate,
        deliveryCompanyId: deliveryCompanyId,
        idempotencyKey: idempotencyKey,
        confirmRepeat: confirmRepeat,
      );

      if (result.status == 201 || result.status == 200) {
        // Refresh orders list
        loadInitialOrders();
      }
    } catch (e) {
      String msg = 'Failed to process reservation.';
      if (e is RateLimitException) msg = e.message;
      if (e is AuthExpiredException) msg = e.message;
      result = OrderReservationResult(status: 500, message: msg);
    }

    _isReservingOrder = false;
    notifyListeners();
    return result;
  }

  /// Initial Load of Buyer Orders
  Future<void> loadInitialOrders() async {
    _isLoadingOrders = true;
    _ordersError = null;
    _ordersOffset = 0;
    _orders = [];
    notifyListeners();

    try {
      final result = await _service.fetchOrders(limit: 20, offset: 0);
      _orders = result.results;
      _ordersOffset = _orders.length;
      _hasMoreOrders = result.next != null;
    } on RateLimitException catch (rle) {
      _ordersError = rle.message;
    } on AuthExpiredException catch (aee) {
      _ordersError = aee.message;
    } catch (e) {
      _ordersError = 'Unable to load orders.';
    }

    _isLoadingOrders = false;
    notifyListeners();
  }

  /// Cancel Order execution
  Future<bool> cancelOrder(String orderId) async {
    final success = await _service.cancelOrder(orderId);
    if (success) {
      // Optimistically update status
      final index = _orders.indexWhere((o) => o.orderId == orderId);
      if (index != -1) {
        final old = _orders[index];
        _orders[index] = BuyerOrder(
          orderId: old.orderId,
          listingId: old.listingId,
          listingTitle: old.listingTitle,
          cropName: old.cropName,
          quantityKg: old.quantityKg,
          totalPrice: old.totalPrice,
          reservationStatus: 'cancelled',
          deliveryDate: old.deliveryDate,
          deliveryCompanyName: old.deliveryCompanyName,
          tripId: old.tripId,
          createdAt: old.createdAt,
        );
        notifyListeners();
      }
    }
    return success;
  }
}
