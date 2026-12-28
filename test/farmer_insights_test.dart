import 'package:farmm/models/farmer_order_model.dart';
import 'package:farmm/services/farmer_insights_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('analytics are read as the guide shows them', () {
    final a = FarmerAnalytics.fromJson({
      'from': '2026-10-01',
      'to': '2026-11-30',
      'active_listings': 2,
      'totals': {
        'orders': 7, 'kg_sold': 11.5, 'revenue': 315.05, 'estimated_revenue': 860.0,
        'orders_by_status': {'completed': 2, 'proposed': 1},
        'preorders': {'orders': 1, 'kg_sold': 0.0, 'revenue': 0.0, 'estimated_revenue': 600.0},
      },
      'by_crop': [
        {'crop_id': 3, 'crop_name': 'Tomato', 'farm_name': 'Dela Cruz Farm', 'active_listings': 1,
         'orders': 5, 'kg_sold': 11.5, 'revenue': 315.05, 'estimated_revenue': 200.0},
      ],
      'by_month': [
        {'month': '2026-10', 'orders': 2, 'kg_sold': 1.5, 'revenue': 15.05, 'estimated_revenue': 0.0},
      ],
    });
    expect(a.activeListings, 2);
    expect(a.totals.revenue, 315.05);
    expect(a.totals.completed, 2);
    expect(a.totals.preorders, 1);
    expect(a.byCrop.single.farmName, 'Dela Cruz Farm');
    expect(a.byMonth.single.month, '2026-10');
  });

  test('a proposal keeps what Staff decided', () {
    final p = CropTypeProposal.tryParse({
      'crop_type_id': 41, 'crop_name': 'Sweet Potato Tops', 'proposed_name': 'Kamote Tops',
      'category': 'vegetable', 'category_name': 'Vegetable', 'status': 'approved',
      'rejection_reason': '', 'matched_to': null,
    })!;
    expect(p.status, 'approved');
    expect(p.proposedName, 'Kamote Tops');
    expect(p.rejectionReason, isNull);
  });

  test('shared pickup: only an Accepted Order a Mover carries, with counts only', () {
    final order = FarmerOrderModel.fromJson({
      'order_id': 140,
      'version': 3,
      'status': 'accepted',
      'fulfilment': 'mover',
      'open_to_shared_pickup': true,
      'pooling': {'nearby_farms': 3, 'total_kg': 120.0, 'window_start': '2026-12-21', 'window_end': '2026-12-23'},
    });
    expect(order.canSharePickup, isTrue);
    expect(order.openToSharedPickup, isTrue);
    expect(order.poolingFarms, 3);
    expect(order.poolingKg, 120);
    final pickup = FarmerOrderModel.fromJson({'order_id': 141, 'version': 3, 'status': 'accepted', 'fulfilment': 'buyer_pickup'});
    expect(pickup.canSharePickup, isFalse);
  });
}
