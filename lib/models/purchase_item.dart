import 'package:hive/hive.dart';

part 'purchase_item.g.dart';

@HiveType(typeId: 7)
class PurchaseItem extends HiveObject {
  @HiveField(0)
  String productId;

  @HiveField(1)
  int quantity;

  @HiveField(2)
  double unitPrice;

  @HiveField(3)
  double gstPercentage;

  @HiveField(4)
  double total;

  PurchaseItem({
    required this.productId,
    required this.quantity,
    required this.unitPrice,
    this.gstPercentage = 0,
    required this.total,
  });

  factory PurchaseItem.fromJson(Map<String, dynamic> json) => PurchaseItem(
    productId: json['productId'],
    quantity: json['quantity'] ?? 0,
    unitPrice: (json['unitPrice'] ?? 0).toDouble(),
    gstPercentage: (json['gstPercentage'] ?? 0).toDouble(),
    total: (json['total'] ?? 0).toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'productId': productId,
    'quantity': quantity,
    'unitPrice': unitPrice,
    'gstPercentage': gstPercentage,
    'total': total,
  };

  PurchaseItem copyWith({
    String? productId,
    int? quantity,
    double? unitPrice,
    double? gstPercentage,
    double? total,
  }) {
    return PurchaseItem(
      productId: productId ?? this.productId,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice ?? this.unitPrice,
      gstPercentage: gstPercentage ?? this.gstPercentage,
      total: total ?? this.total,
    );
  }
}
