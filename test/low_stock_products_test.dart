import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/models/product.dart';
import 'package:tgsoft/providers/inventory_provider.dart';

void main() {
  Product product({
    required String id,
    required int quantity,
    required int lowStockLimit,
  }) {
    return Product(
      id: id,
      name: id,
      code: '',
      category: '',
      subcategory: '',
      brand: '',
      costPrice: 1,
      sellingPrice: 1,
      quantity: quantity,
      lowStockLimit: lowStockLimit,
      hsnCode: '',
    );
  }

  test('uses each product threshold and counts each product id once', () {
    final products = [
      product(id: 'low-custom-limit', quantity: 3, lowStockLimit: 3),
      product(id: 'above-custom-limit', quantity: 4, lowStockLimit: 3),
      product(id: 'default-limit', quantity: 5, lowStockLimit: 5),
      product(id: 'low-custom-limit', quantity: 2, lowStockLimit: 5),
    ];

    expect(lowStockProductsFor(products).map((item) => item.id), [
      'low-custom-limit',
      'default-limit',
    ]);
  });
}
