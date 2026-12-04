// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'payment_terms.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class PaymentTermsAdapter extends TypeAdapter<PaymentTerms> {
  @override
  final int typeId = 2;

  @override
  PaymentTerms read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return PaymentTerms(
      type: fields[0] as PaymentType,
      creditDays: fields[1] as int,
      downPayment: fields[2] as double,
      emiDates: (fields[3] as List).cast<DateTime>(),
      emiAmount: fields[4] as double,
    );
  }

  @override
  void write(BinaryWriter writer, PaymentTerms obj) {
    writer
      ..writeByte(5)
      ..writeByte(0)
      ..write(obj.type)
      ..writeByte(1)
      ..write(obj.creditDays)
      ..writeByte(2)
      ..write(obj.downPayment)
      ..writeByte(3)
      ..write(obj.emiDates)
      ..writeByte(4)
      ..write(obj.emiAmount);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PaymentTermsAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
