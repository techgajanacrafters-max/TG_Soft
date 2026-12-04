import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tgsoft/models/bill_type.dart';
import 'package:tgsoft/models/invoice.dart';
import 'package:tgsoft/models/invoice_item.dart';
import 'package:tgsoft/models/product.dart';

class InvoiceHistoryRecord {
  const InvoiceHistoryRecord({
    required this.documentId,
    required this.invoice,
    required this.date,
    required this.actualTotal,
    required this.subtotal,
    required this.discount,
    required this.gstAmount,
    required this.grandTotal,
    required this.paymentStatus,
    required this.paidAmount,
    required this.balanceDue,
    required this.paymentDetails,
    required this.itemAmounts,
  });

  final String documentId;
  final Invoice invoice;
  final DateTime? date;
  final double? actualTotal;
  final double? subtotal;
  final double? discount;
  final double? gstAmount;
  final double? grandTotal;
  final String? paymentStatus;
  final double? paidAmount;
  final double? balanceDue;
  final Map<String, dynamic> paymentDetails;
  final List<double?> itemAmounts;

  factory InvoiceHistoryRecord.fromFirestore(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();
    return InvoiceHistoryRecord.fromMap(document.id, data);
  }

  factory InvoiceHistoryRecord.fromMap(
    String documentId,
    Map<String, dynamic> data,
  ) {
    final date = _date(data['date']);
    final billTypeValue = data['billType'] ?? data['invoiceType'];
    final billType = _billType(billTypeValue);
    final itemsData = data['items'] is List ? data['items'] as List : const [];
    final itemAmounts = <double?>[];
    final items = <InvoiceItem>[];

    for (final itemValue in itemsData) {
      if (itemValue is! Map) continue;
      final item = Map<String, dynamic>.from(itemValue);
      final price = _number(item['sellingPrice'] ?? item['price']);
      final quantity = _number(item['quantity'])?.toInt();
      final discount = _number(item['discount']);
      itemAmounts.add(_number(item['lineTotal']));
      items.add(
        InvoiceItem(
          product: Product.empty(),
          productId: _text(item['productId']) ?? '',
          productName:
              _text(item['productName']) ??
              _text(item['name']) ??
              'Unnamed item',
          sellingPrice: price ?? 0,
          quantity: quantity ?? 0,
          discount: discount ?? 0,
        ),
      );
    }

    final paymentDetails = data['paymentDetails'] is Map
        ? Map<String, dynamic>.from(data['paymentDetails'] as Map)
        : const <String, dynamic>{};
    final paymentMethod =
        _text(data['paymentMethod']) ?? _text(paymentDetails['method']) ?? '';
    final invoiceNumber =
        _text(data['invoiceNumber']) ??
        _text(data['receiptNumber']) ??
        documentId;
    final invoiceType = billType == BillType.b2b
        ? 'B2B'
        : billType == BillType.b2c
        ? 'B2C'
        : _text(data['invoiceType']) ?? '';
    final gstAmount = _number(data['gstAmount'] ?? data['gst']);

    return InvoiceHistoryRecord(
      documentId: documentId,
      date: date,
      actualTotal: _number(data['actualTotal']),
      subtotal: _number(data['subtotal']),
      discount: _number(data['discount']),
      gstAmount: gstAmount,
      grandTotal: _number(data['grandTotal'] ?? data['finalTotal']),
      paymentStatus:
          _text(data['paymentStatus']) ?? _text(paymentDetails['status']),
      paidAmount:
          _number(data['paidAmount']) ?? _number(paymentDetails['paidAmount']),
      balanceDue:
          _number(data['balanceDue']) ?? _number(paymentDetails['balanceDue']),
      paymentDetails: paymentDetails,
      itemAmounts: List.unmodifiable(itemAmounts),
      invoice: Invoice(
        id: _text(data['id']) ?? documentId,
        shopId: _text(data['shopId']),
        customerName: _text(data['customerName']) ?? '',
        customerPhone: _text(data['customerPhone']) ?? '',
        customerAddress: _text(data['customerAddress']),
        customerEmail: _text(data['customerEmail']),
        salesPerson: _text(data['salesPerson']),
        employeeId: _text(data['employeeId']),
        employeeName: _text(data['employeeName']),
        notes: _text(data['notes']),
        date: date ?? DateTime.fromMillisecondsSinceEpoch(0),
        deliveryDate: _date(data['deliveryDate']),
        items: List.unmodifiable(items),
        discount: _number(data['discount']) ?? 0,
        gst: gstAmount ?? 0,
        paymentMethod: paymentMethod,
        invoiceType: invoiceType,
        billType: billType,
        invoiceNumber: invoiceNumber,
        gstNumber: _text(data['gstNumber']),
        panNumber: _text(data['panNumber']),
        orderNumber: _text(data['orderNumber']),
        dcNumber: _text(data['dcNumber']),
        lrNumber: _text(data['lrNumber']),
        vehicleNumber: _text(data['vehicleNumber']),
        totalBoxes: _text(data['totalBoxes']),
        transport: _text(data['transport']),
        orderDate: _date(data['orderDate']),
        dcDate: _date(data['dcDate']),
        dueDate: _date(data['dueDate']),
        lrDate: _date(data['lrDate']),
        kidsName: _text(data['kidsName']),
        kidsDob: _date(data['kidsDob']),
        type: _text(data['type']),
        selectedBankId: _text(data['selectedBankId']),
      ),
    );
  }
}

BillType? _billType(dynamic value) {
  if (value is BillType) return value;
  if (value is String) {
    switch (value.toLowerCase()) {
      case 'b2b':
        return BillType.b2b;
      case 'b2c':
        return BillType.b2c;
    }
  }
  return null;
}

DateTime? _date(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value)?.toLocal();
  return null;
}

double? _number(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

String? _text(dynamic value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
