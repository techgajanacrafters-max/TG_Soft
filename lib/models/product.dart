  import 'package:hive/hive.dart';

  part 'product.g.dart';

  @HiveType(typeId: 4)
  class Product extends HiveObject {
    @HiveField(0)
    String id;

    @HiveField(1)
    String name;

    @HiveField(2)
    String code;

    @HiveField(3)
    String category;

    @HiveField(4)
    String subcategory;

    @HiveField(5)
    String brand;

    @HiveField(6)
    String description;

    @HiveField(7)
    double costPrice;

    @HiveField(8)
    double sellingPrice;

    @HiveField(9)
    int quantity;

    @HiveField(10)
    int lowStockLimit;

    @HiveField(11)
    DateTime createdAt;

    @HiveField(12)
    String hsnCode;

    @HiveField(13)
    bool trackBatch;

    @HiveField(14)
    String? batchNumber;

    @HiveField(15)
    DateTime? expiryDate;

    @HiveField(16)
    String? imagePath;

    @HiveField(17)
    double? maxDiscount;

    @HiveField(18)
    String? shopId;

    @HiveField(19)
    String? identityKey;

    Product({
      required this.id,
      required this.name,
      required this.code,
      required this.category,
      required this.subcategory,
      required this.brand,
      this.description = '',
      required this.costPrice,
      required this.sellingPrice,
      required this.quantity,
      this.lowStockLimit = 5,
      required this.hsnCode,
      this.trackBatch = false,
      this.batchNumber,
      this.expiryDate,
      DateTime? createdAt,
      this.imagePath,
      this.maxDiscount = 0.0,
      this.shopId,
      this.identityKey,
    }) : createdAt = createdAt ?? DateTime.now();

    // ---------------------------
    // Empty Factory
    // ---------------------------

    factory Product.empty() {
      return Product(
        id: '',
        name: 'Unknown Product',
        code: '',
        category: '',
        subcategory: '',
        brand: '',
        description: '',
        costPrice: 0.0,
        sellingPrice: 0.0,
        quantity: 0,
        hsnCode: '',
        imagePath: '',
        maxDiscount: 0.0,
      );
    }

    // ---------------------------
    // JSON Support
    // ---------------------------

    factory Product.fromJson(Map<String, dynamic> json) {
      return Product(
        id: json['id'],
        name: json['name'],
        code: json['code'] ?? '',
        category: json['category'] ?? '',
        subcategory: json['subcategory'] ?? '',
        brand: json['brand'] ?? '',
        description: json['description'] ?? '',
        costPrice: (json['costPrice'] ?? 0).toDouble(),
        sellingPrice: (json['sellingPrice'] ?? 0).toDouble(),
        quantity: json['quantity'] ?? 0,
        lowStockLimit: json['lowStockLimit'] ?? 5,
        hsnCode: json['hsnCode'] ?? '',
        trackBatch: json['trackBatch'] ?? false,
        batchNumber: json['batchNumber'],
        expiryDate: json['expiryDate'] != null
            ? DateTime.parse(json['expiryDate'])
            : null,
        createdAt: DateTime.parse(json['createdAt']),
        imagePath: json['imagePath'],
        maxDiscount: (json['maxDiscount'] ?? 0.0).toDouble(),
        shopId: json['shopId'] as String?,
        identityKey: json['identityKey'] as String?,
      );
    }

    Map<String, dynamic> toJson() {
      return {
        'id': id,
        'name': name,
        'code': code,
        'category': category,
        'subcategory': subcategory,
        'brand': brand,
        'description': description,
        'costPrice': costPrice,
        'sellingPrice': sellingPrice,
        'quantity': quantity,
        'lowStockLimit': lowStockLimit,
        'createdAt': createdAt.toIso8601String(),
        'hsnCode': hsnCode,
        'trackBatch': trackBatch,
        'batchNumber': batchNumber,
        'expiryDate': expiryDate?.toIso8601String(),
        'imagePath': imagePath,
        'maxDiscount': maxDiscount,
        if (shopId != null) 'shopId': shopId,
        if (identityKey != null) 'identityKey': identityKey,
      };
    }

    // ---------------------------
    // Business Logic
    // ---------------------------

    bool get isLowStock => quantity <= lowStockLimit;
    bool get isOutOfStock => quantity <= 0;
    bool get isInStock => quantity > 0;

    double get profit => sellingPrice - costPrice;

    double get profitPercentage => costPrice > 0 ? (profit / costPrice * 100) : 0;

    // ---------------------------
    // CopyWith
    // ---------------------------

    Product copyWith({
      String? id,
      String? name,
      String? code,
      String? category,
      String? subcategory,
      String? brand,
      String? description,
      double? costPrice,
      double? sellingPrice,
      int? quantity,
      int? lowStockLimit,
      String? hsnCode,
      bool? trackBatch,
      String? batchNumber,
      DateTime? expiryDate,
      String? imagePath,
      double? maxDiscount,
      DateTime? createdAt,
      String? shopId,
      String? identityKey,
    }) {
      return Product(
        id: id ?? this.id,
        name: name ?? this.name,
        code: code ?? this.code,
        category: category ?? this.category,
        subcategory: subcategory ?? this.subcategory,
        brand: brand ?? this.brand,
        description: description ?? this.description,
        costPrice: costPrice ?? this.costPrice,
        sellingPrice: sellingPrice ?? this.sellingPrice,
        quantity: quantity ?? this.quantity,
        lowStockLimit: lowStockLimit ?? this.lowStockLimit,
        hsnCode: hsnCode ?? this.hsnCode,
        trackBatch: trackBatch ?? this.trackBatch,
        batchNumber: batchNumber ?? this.batchNumber,
        expiryDate: expiryDate ?? this.expiryDate,
        imagePath: imagePath ?? this.imagePath,
        maxDiscount: maxDiscount ?? this.maxDiscount,
        createdAt: createdAt,
        shopId: shopId ?? this.shopId,
        identityKey: identityKey ?? this.identityKey,
      );
    }

    @override
    String toString() {
      return 'Product(id: $id, name: $name, quantity: $quantity)';
    }
  }
