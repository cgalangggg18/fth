import 'package:farmm/utils/stable_network_image.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('photos with a new signature are the same cached image', () {
    const a = StableNetworkImage('https://r2.example.com/farmers/7/crops/abc.jpg?X-Amz-Signature=111&X-Amz-Date=1');
    const b = StableNetworkImage('https://r2.example.com/farmers/7/crops/abc.jpg?X-Amz-Signature=222&X-Amz-Date=2');
    const other = StableNetworkImage('https://r2.example.com/farmers/7/crops/def.jpg?X-Amz-Signature=111');
    expect(a, equals(b));
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(equals(other)));
    expect(a.cacheKey, 'https://r2.example.com/farmers/7/crops/abc.jpg');
    expect(const StableNetworkImage('https://x.com/p.png').cacheKey, 'https://x.com/p.png');
  });
}
