import 'package:hive/hive.dart';
import 'package:tgsoft/models/product.dart';

part 'invoice_item.g.dart';

@HiveType(typeId: 9)
class InvoiceItem extends HiveObject {
  @HiveField(0)
  String productId;

  @HiveField(1)
  String productName;

  @HiveField(2)
  double sellingPrice;

  @HiveField(3)
  int quantity;

  @HiveField(4)
  double discount;

  @HiveField(5)
  final Product product;

  InvoiceItem({
    required this.productId,
    required this.productName,
    required this.sellingPrice,
    required this.quantity,
    this.discount = 0.0,
    required this.product,
  });

  double get total => (sellingPrice * quantity) - discount;

  factory InvoiceItem.fromJson(Map<String, dynamic> json) {
    return InvoiceItem(
      productId: json['productId'] ?? '',
      productName: json['productName'] ?? '',
      sellingPrice: (json['sellingPrice'] ?? json['price'] ?? 0).toDouble(),
      quantity: json['quantity'] ?? 0,
      discount: (json['discount'] ?? 0).toDouble(),
      product: Product.empty(),
    );
  }

  Map<String, dynamic> toJson() => {
    'productId': productId,
    'productName': productName,
    'sellingPrice': sellingPrice,
    'quantity': quantity,
    'discount': discount,
  };
}
