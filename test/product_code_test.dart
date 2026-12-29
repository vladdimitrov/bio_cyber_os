import 'package:bio_cyber_os/core/services/product_code.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('plain barcodes pass through', () {
    expect(productCodeFromScan(' 3017620422003 '), '3017620422003');
    expect(productCodeFromScan('96385074'), '96385074');
    expect(productCodeFromScan('036000291452'), '036000291452');
  });

  test('GS1 QR links give the product number', () {
    expect(
      productCodeFromScan('https://id.gs1.org/01/03017620422003/10/ABC?17=271231'),
      '3017620422003',
    );
    expect(
      productCodeFromScan(
        'https://world.openfoodfacts.org/product/3017620422003/nutella',
      ),
      '3017620422003',
    );
  });

  test('medicine DataMatrix gives the product number without batch data', () {
    const gs = '\u001d';
    expect(
      productCodeFromScan('${gs}010301762042200317271231' '10LOT1${gs}21SERIAL'),
      '3017620422003',
    );
    expect(productCodeFromScan(']d2010301762042200310LOT1'), '3017620422003');
    expect(productCodeFromScan('(01)03017620422003(10)LOT1'), '3017620422003');
  });

  test('codes without a product number are refused', () {
    expect(productCodeFromScan('https://example.com/menu'), isNull);
    expect(productCodeFromScan('https://example.com/01/03017620422004'), isNull);
    expect(productCodeFromScan('WIFI:T:WPA;S:home;P:secret;;'), isNull);
    expect(productCodeFromScan(''), isNull);
  });

  test('a usable code wins over others in the same picture', () {
    expect(
      firstProductCode(['https://example.com', null, '3017620422003']),
      '3017620422003',
    );
    expect(firstProductCode(['https://example.com']), isNull);
  });
}
