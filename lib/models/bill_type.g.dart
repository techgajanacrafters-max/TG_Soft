// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'bill_type.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class BillTypeAdapter extends TypeAdapter<BillType> {
  @override
  final int typeId = 13;

  @override
  BillType read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return BillType.b2c;
      case 1:
        return BillType.b2b;
      default:
        return BillType.b2c;
    }
  }

  @override
  void write(BinaryWriter writer, BillType obj) {
    switch (obj) {
      case BillType.b2c:
        writer.writeByte(0);
        break;
      case BillType.b2b:
        writer.writeByte(1);
        break;
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BillTypeAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
