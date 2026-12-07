import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/opex_item.dart';
import 'api_constants.dart';
import 'auth_service.dart';
import 'farm_service.dart';

class OpexService extends ChangeNotifier {
  static final OpexService instance = OpexService._internal();
  factory OpexService() => instance;
  OpexService._internal() {
    _loadDefaultMockOpexItems();
  }

  final List<OpexItem> _items = [];
  bool _isLoading = false;

  List<OpexItem> get items => List.unmodifiable(_items);
  bool get isLoading => _isLoading;

  /// Get items filtered by farm ID
  List<OpexItem> getItemsForFarm(int? farmId) {
    if (farmId == null) return _items;
    return _items.where((i) => i.farmId == null || i.farmId == farmId).toList();
  }

  /// Calculate Category Subtotal
  double getSubtotalForCategory(OpexCategory category, {int? farmId}) {
    final filtered = getItemsForFarm(farmId).where((i) => i.category == category);
    return filtered.fold(0.0, (sum, item) => sum + item.amount);
  }

  /// Calculate Total OPEX (A)
  double getTotalOpex({int? farmId}) {
    final filtered = getItemsForFarm(farmId);
    return filtered.fold(0.0, (sum, item) => sum + item.amount);
  }

  /// GET /api/farmers/opex/
  Future<List<OpexItem>> fetchOpexItems() async {
    _isLoading = true;
    notifyListeners();

    try {
      final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/opex/');
      final response = await http.get(
        url,
        headers: AuthService.authenticatedHeaders,
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        final List data = decoded is List ? decoded : (decoded['results'] ?? decoded['opex_items'] ?? []);

        final List<OpexItem> loaded = [];
        for (var item in data) {
          if (item is Map<String, dynamic>) {
            loaded.add(OpexItem.fromJson(item));
          }
        }

        if (loaded.isNotEmpty) {
          _items
            ..clear()
            ..addAll(loaded);
        }
      }
    } catch (e) {
      debugPrint('❌ fetchOpexItems Exception (Using Mock Repository): $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }

    if (_items.isEmpty) {
      _loadDefaultMockOpexItems();
    }

    return _items;
  }

  /// POST /api/farmers/opex/
  Future<bool> addOpexItem(OpexItem item) async {
    _items.add(item);
    notifyListeners();

    try {
      final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/opex/');
      final response = await http.post(
        url,
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode(item.toJson()),
      ).timeout(const Duration(seconds: 10));

      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      debugPrint('❌ addOpexItem Exception (Saved locally): $e');
      return true;
    }
  }

  /// PATCH /api/farmers/opex/{id}/
  Future<bool> updateOpexItem(OpexItem item) async {
    final index = _items.indexWhere((i) => i.id == item.id);
    if (index != -1) {
      _items[index] = item;
      notifyListeners();
    }

    try {
      final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/opex/${item.id}/');
      var response = await http.patch(
        url,
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode(item.toJson()),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 405) {
        response = await http.put(
          url,
          headers: AuthService.authenticatedHeaders,
          body: jsonEncode(item.toJson()),
        ).timeout(const Duration(seconds: 10));
      }

      return response.statusCode == 200 || response.statusCode == 204;
    } catch (e) {
      debugPrint('❌ updateOpexItem Exception (Updated locally): $e');
      return true;
    }
  }

  /// DELETE /api/farmers/opex/{id}/
  Future<bool> deleteOpexItem(String id) async {
    _items.removeWhere((i) => i.id == id);
    notifyListeners();

    try {
      final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/opex/$id/');
      final response = await http.delete(
        url,
        headers: AuthService.authenticatedHeaders,
      ).timeout(const Duration(seconds: 8));

      return response.statusCode == 200 || response.statusCode == 204 || response.statusCode == 404;
    } catch (e) {
      debugPrint('❌ deleteOpexItem Exception (Deleted locally): $e');
      return true;
    }
  }

  void _loadDefaultMockOpexItems() {
    final farmId = FarmService.instance.selectedFarmId ?? 1;
    final now = DateTime.now();

    _items.clear();
    _items.addAll([
      OpexItem(
        id: 'op101',
        farmId: farmId,
        category: OpexCategory.inputs,
        itemName: 'Seeds',
        amount: 4500.00,
        date: now.subtract(const Duration(days: 15)),
        notes: 'High-yield hybrid onion seeds',
      ),
      OpexItem(
        id: 'op102',
        farmId: farmId,
        category: OpexCategory.inputs,
        itemName: 'Fertilizers',
        amount: 3200.00,
        date: now.subtract(const Duration(days: 10)),
        notes: 'NPK 14-14-14 organic blend',
      ),
      OpexItem(
        id: 'op103',
        farmId: farmId,
        category: OpexCategory.feedAndSupplies,
        itemName: 'General farm supplies',
        amount: 1800.00,
        date: now.subtract(const Duration(days: 8)),
        notes: 'Drip irrigation pipes & connectors',
      ),
      OpexItem(
        id: 'op104',
        farmId: farmId,
        category: OpexCategory.equipmentAndFuel,
        itemName: 'Diesel and Oil (for farm use)',
        amount: 2500.00,
        date: now.subtract(const Duration(days: 3)),
        notes: 'Fuel for water pump engine',
      ),
    ]);
    notifyListeners();
  }
}
