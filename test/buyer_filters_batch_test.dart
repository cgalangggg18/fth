import 'package:farmm/screens/buyer_dashboard/browse_filters.dart';
import 'package:farmm/services/crop_service.dart';
import 'package:flutter_test/flutter_test.dart';

CropData _listing(int id, {String? category, String level = 'fresh'}) => CropService.parseMarketplaceListing({
      'listing_id': id,
      'title': 'Listing $id',
      'crop_name': 'Crop $id',
      'price_per_kg': 40,
      'available_stock_kg': 100,
      'is_preorder': false,
      'category': ?category,
      'category_name': category == null ? null : '${category[0].toUpperCase()}${category.substring(1)}',
      'freshness': {'good_until': '2026-12-30', 'days_left': 5, 'level': level},
    });

void main() {
  test('the Category filter and "Fresh harvests only"', () {
    final all = [
      _listing(1, category: 'vegetable'),
      _listing(2, category: 'fruit', level: 'use_soon'),
      _listing(3, category: 'vegetable', level: 'past'),
    ];
    expect(all.first.category, 'vegetable');
    expect(all.first.categoryName, 'Vegetable');
    List<String?> ids(BrowseFilters f) => f.apply(all).map((c) => c.listingId).toList();
    expect(ids(const BrowseFilters(category: 'vegetable')), ['1', '3']);
    expect(ids(const BrowseFilters(freshOnly: true)), ['1']);
    expect(const BrowseFilters(category: 'fruit', freshOnly: true).activeCount, 2);
    expect(const BrowseFilters(category: 'fruit').copyWith(category: null).category, isNull);
  });
}
