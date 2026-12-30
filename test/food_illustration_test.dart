import 'package:bio_cyber_os/core/services/food_illustration.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('matches only exact generic English or Bulgarian food names', () {
    expect(foodIllustrationIndex(name: ' apple '), 0);
    expect(foodIllustrationIndex(name: 'БАНАН'), 1);
    expect(foodIllustrationIndex(name: 'бадеми'), 30);
    expect(foodIllustrationIndex(name: 'olive oil'), 31);
    expect(foodIllustrationIndex(name: 'ябълков сок'), isNull);
    expect(foodIllustrationIndex(name: 'apple juice'), isNull);
    expect(foodIllustrationIndex(name: 'aspirin'), isNull);
  });
  test('never substitutes an illustration for branded or barcode products', () {
    expect(foodIllustrationIndex(name: 'apple', barcode: '123456789'), isNull);
    expect(foodIllustrationIndex(name: 'yogurt', brand: 'Brand'), isNull);
    expect(foodIllustrationIndex(name: 'кисело мляко', brand: 'Brand'), isNull);
  });
}
