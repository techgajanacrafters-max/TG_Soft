// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'purchase_invoice.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class PurchaseInvoiceAdapter extends TypeAdapter<PurchaseInvoice> {
  @override
  final int typeId = 8;

  @override
  PurchaseInvoice read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return PurchaseInvoice(
      id: fields[0] as String,
      invoiceNumber: fields[1] as String,
      invoiceDate: fields[2] as DateTime,
      dealerId: fields[3] as String,
      items: (fields[4] as List).cast<PurchaseItem>(),
      subtotal: fields[5] as double,
      gstAmount: fields[6] as double,
      total: fields[7] as double,
      isGst: fields[8] as bool,
      paymentTerms: fields[9] as PaymentTerms,
      payments: (fields[10] as List).cast<PaymentRecord>(),
      createdAt: fields[11] as DateTime?,
      remarks: fields[12] as String?,
      dealerName: fields[13] as String?,
      shopId: fields[14] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, PurchaseInvoice obj) {
    writer
      ..writeByte(15)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.invoiceNumber)
      ..writeByte(2)
      ..write(obj.invoiceDate)
      ..writeByte(3)
      ..write(obj.dealerId)
      ..writeByte(4)
      ..write(obj.items)
      ..writeByte(5)
      ..write(obj.subtotal)
      ..writeByte(6)
      ..write(obj.gstAmount)
      ..writeByte(7)
      ..write(obj.total)
      ..writeByte(8)
      ..write(obj.isGst)
      ..writeByte(9)
      ..write(obj.paymentTerms)
      ..writeByte(10)
      ..write(obj.payments)
      ..writeByte(11)
      ..write(obj.createdAt)
      ..writeByte(12)
      ..write(obj.remarks)
      ..writeByte(13)
      ..write(obj.dealerName)
      ..writeByte(14)
      ..write(obj.shopId);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PurchaseInvoiceAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
