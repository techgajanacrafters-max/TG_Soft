import '../models/invoice.dart';

Map<String, Object?> buildCreateInvoiceCallableRequest({
  required Invoice invoice,
  required String shopId,
  required double actualTotal,
  required double subtotal,
  required double grandTotal,
  DateTime? createdAt,
}) {
  final invoiceData = <String, Object?>{
    'id': invoice.id,
    'receiptNumber': invoice.invoiceNumber,
    'invoiceNumber': invoice.invoiceNumber,
    'customerName': invoice.customerName,
    'customerPhone': invoice.customerPhone,
    'customerAddress': invoice.customerAddress,
    'invoiceType': invoice.invoiceType,
    'billType': invoice.invoiceType,
    'shopId': shopId,
    'employeeId': invoice.employeeId,
    'employeeName': invoice.employeeName,
    'deliveryDate': _serializeDate(invoice.deliveryDate),
    'date': _serializeDate(invoice.date),
    'createdAt': _serializeDate(createdAt ?? DateTime.now()),
    'actualTotal': actualTotal,
    'subtotal': subtotal,
    'discount': invoice.discount,
    'gst': invoice.gst,
    'gstAmount': invoice.gst,
    'grandTotal': grandTotal,
    'finalTotal': grandTotal,
    'paymentMethod': invoice.paymentMethod,
    'paymentDetails': <String, Object?>{'method': invoice.paymentMethod},
    'type': invoice.type,
    'salesPerson': invoice.salesPerson,
    'notes': invoice.notes,
    'items': invoice.items
        .map(
          (item) => <String, Object?>{
            'productId': item.productId,
            'productName': item.productName,
            'sellingPrice': item.sellingPrice,
            'price': item.sellingPrice,
            'quantity': item.quantity,
            'discount': item.discount,
            'lineTotal': item.total,
          },
        )
        .toList(),
    'totalItems': invoice.totalItems,
    'gupshupMessageId': null,
    'whatsappStatus': 'pending',
    'whatsappPhone': invoice.customerPhone,
    'whatsappSentAt': null,
  };

  if (invoice.billType?.name == 'b2b') {
    invoiceData.addAll({
      'gstNumber': invoice.gstNumber,
      'panNumber': invoice.panNumber,
      'orderNumber': invoice.orderNumber,
      'orderDate': _serializeDate(invoice.orderDate),
      'dcNumber': invoice.dcNumber,
      'dcDate': _serializeDate(invoice.dcDate),
      'lrNumber': invoice.lrNumber,
      'lrDate': _serializeDate(invoice.lrDate),
      'dueDate': _serializeDate(invoice.dueDate),
      'totalBoxes': invoice.totalBoxes,
      'transport': invoice.transport,
      'vehicleNumber': invoice.vehicleNumber,
      'selectedBankId': invoice.selectedBankId,
    });
  }

  return {'invoiceId': invoice.id, 'invoice': invoiceData};
}

String? _serializeDate(DateTime? date) => date?.toUtc().toIso8601String();
