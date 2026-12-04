import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/product.dart';

class ProductIdentity {
  static String identityFor(Product product) {
    return identityForValues(
      code: product.code,
      name: product.name,
      brand: product.brand,
      category: product.category,
      subcategory: product.subcategory,
      hsnCode: product.hsnCode,
    );
  }

  static String identityForValues({
    required String code,
    required String name,
    required String brand,
    required String category,
    required String subcategory,
    required String hsnCode,
  }) {
    final normalizedCode = _normalize(code);
    if (normalizedCode.isNotEmpty) return 'code:$normalizedCode';

    final normalizedName = _normalize(name);
    if (normalizedName.isEmpty) {
      throw ArgumentError('Product name is required to identify a product.');
    }

    return 'details:${jsonEncode([normalizedName, _normalize(brand), _normalize(category), _normalize(subcategory), _normalize(hsnCode)])}';
  }

  static String keyFor(String shopId, Product product) {
    final identity = identityFor(product);
    return sha256.convert(utf8.encode('$shopId\u0000$identity')).toString();
  }

  static String _normalize(String value) => value.trim().toLowerCase();
}

class ProductAlreadyExistsException implements Exception {
  const ProductAlreadyExistsException();

  String get message =>
      'A product with this code or matching product details already exists in this business.';

  @override
  String toString() => message;
}
