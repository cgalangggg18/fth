import 'package:farmm/services/ratings_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a rating of me says which role it came from', () {
    final r = ReceivedRating.tryParse({'rating_id': 1, 'from': 'a former user', 'from_role': 'mover', 'stars': 4})!;
    expect(r.fromRole, 'mover');
    expect(ReceivedRating.tryParse({'rating_id': 2, 'from': 'a Buyer'})!.fromRole, isNull);
  });
}
