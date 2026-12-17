import 'package:farmm/models/buyer_farmer_profile.dart';
import 'package:farmm/screens/buyer_dashboard/browse_filters.dart';
import 'package:farmm/screens/buyer_dashboard/buyer_farmers_tab.dart';
import 'package:farmm/services/crop_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// The buyer feed (`GET /api/businesses/listings/`) and what the buyer
/// screens can show from it: the farmer's name, the farm's location and the
/// harvest date.
void main() {
  // What the server sends today (Dec 2026): no name, no place, no dates.
  Map<String, dynamic> today() => {
        'listing_id': 18,
        'title': 'Peanut',
        'crop_name': 'Peanut',
        'farm_name': null,
        'farmer_id': 83,
        'calendar_id': 18,
        'price_per_kg': 75.0,
        'available_stock_kg': 50.0,
        'image_url': null,
        'stage_photos': [],
      };

  // The same listing with the farmer, farm and calendar added, in the shapes
  // the farmer endpoints already use (/api/farmers/me/, /api/farmers/farms/,
  // the crop calendar).
  Map<String, dynamic> withFarmerInfo() => {
        ...today(),
        'farmer': {'farmer_id': 83, 'first_name': 'Juan', 'middle_name': 'Santos', 'last_name': 'Dela Cruz'},
        'farm': {
          'farm_id': 44,
          'farm_name': null,
          'address': {
            'street_address': '12 Mabini St',
            'barangay': 'Balucuc',
            'municipality_city': 'Apalit',
            'province': 'Pampanga',
            'postal_code': '2016',
            'gps_coordinates': '14.95,120.76',
          },
        },
        'calendar': {
          'calendar_id': 18,
          'planting_start': '2026-10-01',
          'harvesting_start': '2027-01-10',
          'harvesting_end': '2027-01-20',
        },
      };

  test("today's feed has no farmer name, location or harvest date", () {
    final crop = CropService.parseMarketplaceListing(today());
    expect(crop.farmerId, '83');
    expect(crop.farmerName, isNull);
    expect(crop.farmLocation, isNull);
    expect(crop.hasHarvestDate, isFalse);
  });

  test('nested farmer, farm address and calendar are read', () {
    final crop = CropService.parseMarketplaceListing(withFarmerInfo());
    expect(crop.listingId, '18');
    expect(crop.farmerId, '83');
    expect(crop.farmerName, 'Juan Dela Cruz');
    expect(crop.farmLocation, 'Brgy. Balucuc, Apalit, Pampanga');
    expect(crop.hasHarvestDate, isTrue);
    expect(crop.harvestDate, DateTime(2027, 1, 10));
    expect(crop.harvestEndDate, DateTime(2027, 1, 20));
    expect(crop.hasPlantingDate, isTrue);
    expect(crop.plantingDate, DateTime(2026, 10, 1));
  });

  test('flat keys work too', () {
    final crop = CropService.parseMarketplaceListing({
      ...today(),
      'farmer_first_name': 'Juan',
      'farmer_last_name': 'Dela Cruz',
      'barangay': 'Balucuc',
      'municipality_city': 'Apalit',
      'province': 'Pampanga',
      'harvesting_start': '2027-01-10',
    });
    expect(crop.farmerName, 'Juan Dela Cruz');
    expect(crop.farmLocation, 'Brgy. Balucuc, Apalit, Pampanga');
    expect(crop.harvestDate, DateTime(2027, 1, 10));
  });

  test('buyers never see the street or GPS', () {
    final place = CropService.publicPlace(withFarmerInfo()['farm']);
    expect(place, 'Brgy. Balucuc, Apalit, Pampanga');
    expect(place, isNot(contains('Mabini')));
    expect(place, isNot(contains('14.95')));
  });

  test('a free-text address is never shown (it may hold the street)', () {
    final crop = CropService.parseMarketplaceListing({
      ...today(),
      'address': '12 Mabini St, Balucuc, Apalit, Pampanga',
      'farm': {'farm_id': 44, 'address': '12 Mabini St, Balucuc, Apalit, Pampanga'},
    });
    expect(crop.farmLocation, isNull);
  });

  test('farm nested in the farmer, as /api/farmers/me/ sends it', () {
    final crop = CropService.parseMarketplaceListing({
      ...today(),
      'farmer': {
        'user_id': 83,
        'first_name': 'Juan',
        'last_name': 'Dela Cruz',
        'is_verified': 1,
        'farm': withFarmerInfo()['farm'],
      },
    });
    expect(crop.farmerName, 'Juan Dela Cruz');
    expect(crop.farmerVerified, isTrue);
    expect(crop.farmLocation, 'Brgy. Balucuc, Apalit, Pampanga');
  });

  test('is_verified false is not shown as verified', () {
    final crop = CropService.parseMarketplaceListing({
      ...today(),
      'farmer': {'user_id': 90, 'first_name': 'Pedro', 'last_name': 'Reyes', 'is_verified': false},
    });
    expect(crop.farmerId, isNotNull);
    expect(crop.farmerVerified, isFalse);
    expect(FarmerPublicProfile.fromListings(crop.farmerId!, [crop]).isVerified, isFalse);
    // Without any flag, a farmer id still means verified (today's feed).
    expect(CropService.parseMarketplaceListing(today()).farmerVerified, isTrue);
  });

  test('address variants: farm_location map, city_municipality, "null" text', () {
    expect(
      CropService.publicPlace({
        'farm_location': {'barangay': 'null', 'city_municipality': 'Apalit', 'province': 'Pampanga'},
      }),
      'Apalit, Pampanga',
    );
    // The fuller address wins over a lone top-level province.
    expect(
      CropService.publicPlace({
        'province': 'Pampanga',
        'address': {'barangay': 'Balucuc', 'municipality_city': 'Apalit', 'province': 'Pampanga'},
      }),
      'Brgy. Balucuc, Apalit, Pampanga',
    );
  });

  test('calendar id from a nested calendar "id"', () {
    final item = {...today(), 'calendar_id': null, 'calendar': {'id': 18, 'harvesting_start': '2027-01-10'}};
    final crop = CropService.parseMarketplaceListing(item);
    expect(crop.calendarId, '18');
    expect(crop.listingId, '18');
    expect(crop.harvestDate, DateTime(2027, 1, 10));
  });

  test('a barangay is not taken as the city', () {
    final place = ListingPlace.parse('Brgy. Balucuc, Pampanga');
    expect(place.city, isNull);
    expect(place.province, 'Pampanga');
    expect(ListingPlace.parse('Brgy. Balucuc, Apalit, Pampanga').city, 'Apalit');
  });

  test('listings without a farmer id are grouped by farmer name', () {
    CropData unnamed(String first, String last) => CropService.parseMarketplaceListing({
          ...today(),
          'farmer_id': null,
          'farmer_first_name': first,
          'farmer_last_name': last,
        });
    final groups = groupListingsByFarmer([unnamed('Ana', 'Cruz'), unnamed('Ben', 'Lim')]);
    expect(groups.map((g) => g.displayName), containsAll(['Ana Cruz', 'Ben Lim']));
    expect(groups.any((g) => g.isOther), isFalse);
  });

  test('farmer profile built from the feed shows name and location', () {
    final crop = CropService.parseMarketplaceListing(withFarmerInfo());
    final profile = FarmerPublicProfile.fromListings('83', [crop]);
    expect(profile.name, 'Juan Dela Cruz');
    expect(profile.location, 'Brgy. Balucuc, Apalit, Pampanga');
    expect(profile.listings.single.hasHarvestDate, isTrue);
  });

  test('farmer profile endpoint with one nested farm', () {
    final profile = FarmerPublicProfile.fromJson('83', {
      'farmer_id': 83,
      'first_name': 'Juan',
      'last_name': 'Dela Cruz',
      'farm': withFarmerInfo()['farm'],
      'listings': [withFarmerInfo()],
    });
    expect(profile.name, 'Juan Dela Cruz');
    expect(profile.location, 'Brgy. Balucuc, Apalit, Pampanga');
    expect(profile.farms.single.location, 'Brgy. Balucuc, Apalit, Pampanga');
    expect(profile.listings.single.harvestDate, DateTime(2027, 1, 10));
  });

  test('null or empty top-level date keys do not wipe nested calendar harvest dates', () {
    final crop = CropService.parseMarketplaceListing({
      ...today(),
      'harvesting_start': null,
      'expected_harvest_date': '',
      'harvest_date': null,
      'calendar': {
        'calendar_id': 18,
        'harvesting_start': '2027-01-10',
        'harvesting_end': '2027-01-20',
      },
    });
    expect(crop.hasHarvestDate, isTrue);
    expect(crop.harvestDate, DateTime(2027, 1, 10));
    expect(crop.harvestEndDate, DateTime(2027, 1, 20));
  });

  test('calendar nested inside crop and exact date over month fallback are read', () {
    final crop = CropService.parseMarketplaceListing({
      ...today(),
      'expected_harvest_month': '2027-01',
      'crop': {
        'crop_id': 9,
        'calendar': {
          'calendar_id': 18,
          'harvesting_start': '2027-01-10',
          'harvesting_end': '2027-01-18',
          'planting_start': '2026-10-01',
        },
      },
    });
    expect(crop.hasHarvestDate, isTrue);
    expect(crop.harvestDate, DateTime(2027, 1, 10));
    expect(crop.harvestEndDate, DateTime(2027, 1, 18));
    expect(crop.hasPlantingDate, isTrue);
    expect(crop.plantingDate, DateTime(2026, 10, 1));
  });

  test('mergeFarmerProfile fills missing harvest dates, farmer name and location on feed listings', () {
    final bareFeedListing = CropService.parseMarketplaceListing(today());
    expect(bareFeedListing.hasHarvestDate, isFalse);
    expect(bareFeedListing.farmerName, isNull);
    expect(bareFeedListing.farmLocation, isNull);

    final profile = FarmerPublicProfile.fromJson('83', {
      'farmer_id': 83,
      'first_name': 'Juan',
      'last_name': 'Dela Cruz',
      'farm': withFarmerInfo()['farm'],
      'listings': [withFarmerInfo()],
    });

    final changed = CropService.mergeFarmerProfile([bareFeedListing], profile);
    expect(changed, isTrue);
    expect(bareFeedListing.farmerName, 'Juan Dela Cruz');
    expect(bareFeedListing.farmLocation, 'Brgy. Balucuc, Apalit, Pampanga');
    expect(bareFeedListing.hasHarvestDate, isTrue);
    expect(bareFeedListing.harvestDate, DateTime(2027, 1, 10));
    expect(bareFeedListing.harvestEndDate, DateTime(2027, 1, 20));
  });
}
