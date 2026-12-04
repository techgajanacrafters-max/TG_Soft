// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sales_invoice.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class SalesInvoiceAdapter extends TypeAdapter<SalesInvoice> {
  @override
  final int typeId = 10;

  @override
  SalesInvoice read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return SalesInvoice(
      id: fields[0] as String,
      invoiceNumber: fields[1] as String,
      customerName: fields[2] as String,
      customerPhone: fields[3] as String,
      date: fields[4] as DateTime,
      items: (fields[6] as List).cast<InvoiceItem>(),
      paymentMode: fields[9] as PaymentMode,
      deliveryDate: fields[5] as DateTime?,
      customerAddress: fields[10] as String?,
      customerEmail: fields[11] as String?,
      salesPerson: fields[12] as String?,
      notes: fields[13] as String?,
      discount: fields[7] as double,
      gst: fields[8] as double,
      invoiceType: fields[14] as String,
      billType: fields[15] as BillType?,
      grandTotal: fields[16] as double,
      totalItems: fields[17] as int,
      kidsName: fields[18] as String?,
      kidsDob: fields[19] as DateTime?,
      shopId: fields[20] as String?,
      employeeId: fields[21] as String?,
      employeeName: fields[22] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, SalesInvoice obj) {
    writer
      ..writeByte(23)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.invoiceNumber)
      ..writeByte(2)
      ..write(obj.customerName)
      ..writeByte(3)
      ..write(obj.customerPhone)
      ..writeByte(4)
      ..write(obj.date)
      ..writeByte(5)
      ..write(obj.deliveryDate)
      ..writeByte(6)
      ..write(obj.items)
      ..writeByte(7)
      ..write(obj.discount)
      ..writeByte(8)
      ..write(obj.gst)
      ..writeByte(9)
      ..write(obj.paymentMode)
      ..writeByte(10)
      ..write(obj.customerAddress)
      ..writeByte(11)
      ..write(obj.customerEmail)
      ..writeByte(12)
      ..write(obj.salesPerson)
      ..writeByte(13)
      ..write(obj.notes)
      ..writeByte(14)
      ..write(obj.invoiceType)
      ..writeByte(15)
      ..write(obj.billType)
      ..writeByte(16)
      ..write(obj.grandTotal)
      ..writeByte(17)
      ..write(obj.totalItems)
      ..writeByte(18)
      ..write(obj.kidsName)
      ..writeByte(19)
      ..write(obj.kidsDob)
      ..writeByte(20)
      ..write(obj.shopId)
      ..writeByte(21)
      ..write(obj.employeeId)
      ..writeByte(22)
      ..write(obj.employeeName);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SalesInvoiceAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
