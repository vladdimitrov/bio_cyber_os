import 'dart:typed_data';

import 'package:bio_cyber_os/core/services/product_photo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Only HTTPS Open Food Facts hosts supply remote images', () {
    expect(
      catalogPhotoUrl('https://images.openfoodfacts.org/images/products/a.jpg'),
      isNotNull,
    );
    expect(
      catalogPhotoUrl('https://images.openfoodfacts.org.evil.example/a.jpg'),
      isNull,
    );
    expect(catalogPhotoUrl('http://images.openfoodfacts.org/a.jpg'), isNull);
    expect(catalogPhotoUrl('https://evil.example/a.jpg'), isNull);
  });
  test('Photo drafts preserve existing schema-independent records', () {
    final existing = ProductPhotoDraft({'name': 'Existing product'});
    expect(existing.changed, isFalse);
    expect(existing.path, isNull);
    final imported = ProductPhotoDraft(
      null,
      catalogUrl: 'https://images.openfoodfacts.org/a.jpg',
    );
    expect(imported.changed, isTrue);
    imported.clear();
    expect(imported.remote, isNull);
    expect(imported.changed, isTrue);
  });
  test('Photo draft checks size and signature and keeps local choice', () {
    final draft = ProductPhotoDraft(null);
    expect(() => draft.chooseLocal(Uint8List(20)), throwsFormatException);
    final jpeg = Uint8List.fromList([255, 216, 255, 1, 2, 3]);
    draft.chooseLocal(jpeg);
    expect(draft.bytes, jpeg);
    draft.chooseCatalog('https://images.openfoodfacts.org/a.jpg');
    expect(draft.remote, isNull);
    expect(draft.changed, isTrue);
  });
}
