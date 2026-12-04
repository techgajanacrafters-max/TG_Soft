// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'product.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class ProductAdapter extends TypeAdapter<Product> {
  @override
  final int typeId = 4;

  @override
  Product read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return Product(
      id: fields[0] as String,
      name: fields[1] as String,
      code: fields[2] as String,
      category: fields[3] as String,
      subcategory: fields[4] as String,
      brand: fields[5] as String,
      description: fields[6] as String,
      costPrice: fields[7] as double,
      sellingPrice: fields[8] as double,
      quantity: fields[9] as int,
      lowStockLimit: fields[10] as int,
      hsnCode: fields[12] as String,
      trackBatch: fields[13] as bool,
      batchNumber: fields[14] as String?,
      expiryDate: fields[15] as DateTime?,
      createdAt: fields[11] as DateTime?,
      imagePath: fields[16] as String?,
      maxDiscount: fields[17] as double?,
      shopId: fields[18] as String?,
      identityKey: fields[19] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, Product obj) {
    writer
      ..writeByte(20)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.code)
      ..writeByte(3)
      ..write(obj.category)
      ..writeByte(4)
      ..write(obj.subcategory)
      ..writeByte(5)
      ..write(obj.brand)
      ..writeByte(6)
      ..write(obj.description)
      ..writeByte(7)
      ..write(obj.costPrice)
      ..writeByte(8)
      ..write(obj.sellingPrice)
      ..writeByte(9)
      ..write(obj.quantity)
      ..writeByte(10)
      ..write(obj.lowStockLimit)
      ..writeByte(11)
      ..write(obj.createdAt)
      ..writeByte(12)
      ..write(obj.hsnCode)
      ..writeByte(13)
      ..write(obj.trackBatch)
      ..writeByte(14)
      ..write(obj.batchNumber)
      ..writeByte(15)
      ..write(obj.expiryDate)
      ..writeByte(16)
      ..write(obj.imagePath)
      ..writeByte(17)
      ..write(obj.maxDiscount)
      ..writeByte(18)
      ..write(obj.shopId)
      ..writeByte(19)
      ..write(obj.identityKey);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProductAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
