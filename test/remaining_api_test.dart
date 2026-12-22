import 'package:farmm/screens/buyer_dashboard/browse_filters.dart';
import 'package:farmm/screens/logistics_dashboard/job_filters.dart';
import 'package:farmm/services/crop_service.dart';
import 'package:farmm/services/farmer_insights_service.dart';
import 'package:farmm/services/listing_management_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the Regional Crop Calendar keeps its disclaimer', () {
    final cal = RegionalCalendar.fromJson({
      'crop_type_id': 3,
      'crop_name': 'Tomato',
      'disclaimer': 'Typical seasons in Central Luzon, for planning only: not a guarantee of yield.',
      'seasons': [
        {'season_id': 1, 'area': 'Pampanga', 'summary': 'Tomato is usually planted in Pampanga from October to November.',
         'availability': 'Usually available from January to May (Pampanga).', 'source': 'DA Region III'},
      ],
    });
    expect(cal.disclaimer, contains('not a guarantee'));
    expect(cal.seasons.single.area, 'Pampanga');
  });

  test('a Crop not listed yet', () {
    final c = FarmerCrop.tryParse({'crop_id': 7, 'farm_id': 3, 'crop_type_id': 41, 'crop_name': 'Kamote Tops', 'batch_number': ''})!;
    expect(c.cropId, 7);
    expect(c.cropTypeId, 41);
  });

  test('the listing price suggestion carries the Reference Price', () {
    final p = ListingPricing.fromJson({
      'listing_id': 11, 'markup_per_kg': '5.00', 'suggested_price_per_kg': '8.00',
      'reference_price': {'low': '40.00', 'high': '55.00', 'source': 'DA Bantay Presyo', 'observed_on': '2026-12-18', 'is_old': false},
    });
    expect(p.referencePrice!.high, 55);
  });

  test('straight-line km go to the server; pickup dates filter here too', () {
    final f = JobFilters(maxKmToPickup: 25, pickupFrom: DateTime(2026, 12, 22), pickupTo: DateTime(2026, 12, 24));
    expect(f.serverQuery, 'max_km_to_pickup=25.00');
    expect(f.toServer()['pickup_from'], '2026-12-22');
    expect(f.activeCount, 2);
    final back = JobFilters.fromServer(Map<String, dynamic>.from(f.toServer()));
    expect(back.maxKmToPickup, 25);
    expect(back.pickupTo, DateTime(2026, 12, 24));
  });

  test('buyer: pre-order harvest dates leave listings with stock out', () {
    CropData listing(int id, {bool preorder = false, String? start, String? end}) => CropService.parseMarketplaceListing({
          'listing_id': id,
          'title': 'L$id',
          'crop_name': 'Crop',
          'price_per_kg': 40,
          'available_stock_kg': preorder ? 0 : 100,
          'is_preorder': preorder,
          'preorder_available_kg': preorder ? 80 : null,
          'harvesting_start': ?start,
          'harvesting_end': ?end,
        });
    final all = [
      listing(1),
      listing(2, preorder: true, start: '2027-01-10', end: '2027-01-20'),
      listing(3, preorder: true, start: '2027-03-01', end: '2027-03-10'),
    ];
    final f = BrowseFilters(harvestFrom: DateTime(2027, 1, 15), harvestTo: DateTime(2027, 1, 31));
    expect(f.apply(all).map((c) => c.listingId), ['2']);
  });
}
