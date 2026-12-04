import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/models/product.dart';
import 'package:tgsoft/services/product_identity.dart';

void main() {
  Product product({
    String code = '',
    String name = 'Blue Shirt',
    String brand = 'TG',
    String category = 'Clothing',
    String subcategory = 'Shirts',
    String hsnCode = '6105',
  }) {
    return Product(
      id: 'product-id',
      name: name,
      code: code,
      category: category,
      subcategory: subcategory,
      brand: brand,
      costPrice: 10,
      sellingPrice: 20,
      quantity: 3,
      hsnCode: hsnCode,
    );
  }

  test('uses the normalized product code as the primary identity', () {
    expect(
      ProductIdentity.identityFor(product(code: '  AbC-10 ')),
      ProductIdentity.identityFor(product(code: 'abc-10')),
    );
    expect(
      ProductIdentity.identityFor(product(code: 'abc-10')),
      isNot(ProductIdentity.identityFor(product(code: 'abc-11'))),
    );
  });

  test('fallback identity requires an exact normalized details match', () {
    expect(
      ProductIdentity.identityFor(product(name: 'Blue Shirt')),
      ProductIdentity.identityFor(product(name: ' blue shirt ')),
    );
    expect(
      ProductIdentity.identityFor(product(name: 'Blue Shirt')),
      isNot(ProductIdentity.identityFor(product(name: 'Blue Shirt XL'))),
    );
  });

  test('identity keys are isolated by shop', () {
    final item = product(code: 'abc-10');
    expect(
      ProductIdentity.keyFor('shop-a', item),
      isNot(ProductIdentity.keyFor('shop-b', item)),
    );
  });
}
